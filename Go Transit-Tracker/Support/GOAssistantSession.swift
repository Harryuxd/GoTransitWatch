//
//  GOAssistantSession.swift
//  Go Transit-Tracker
//
//  Ask GO orchestrator: gathers focused GO facts + trip cards, then streams a
//  short model caption (Foundation Models or Pro cloud). Cards use GoTripCard.
//

import Foundation
import Combine
#if canImport(FoundationModels)
import FoundationModels
#endif

struct GOAssistantMessage: Identifiable, Equatable {
    enum Role: String {
        case user
        case assistant
        case system
    }

    let id: UUID
    let role: Role
    var text: String
    var backendLabel: String?
    var trips: [GOAssistantTripAttachment]
    let createdAt: Date

    init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        backendLabel: String? = nil,
        trips: [GOAssistantTripAttachment] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.backendLabel = backendLabel
        self.trips = trips
        self.createdAt = createdAt
    }
}

@MainActor
final class GOAssistantSession: ObservableObject {
    @Published private(set) var messages: [GOAssistantMessage] = []
    @Published private(set) var isGenerating = false
    @Published private(set) var availability: GOAssistantAvailability = .current()
    @Published var errorMessage: String?
    @Published private(set) var lastBackendLabel: String?
    @Published private(set) var conversationID: UUID?
    @Published private(set) var conversationTitle: String = "New chat"

    private var context = GOAssistantContext()
    private var inFlight: Task<Void, Never>?
    private var conversationCreatedAt = Date()
    #if canImport(FoundationModels)
    private var toolBox: GOAssistantToolContextBox?
    #endif

    private static let replyInstructions = """
    You are a practical GO ride helper — not a chatty chatbot.
    Lead with what the rider should do next (board where, which train, or which alternate station).
    Reply in at most 3 short sentences. Use concrete station names and times from FACTS only.
    If FACTS include ACTION / alternate stations / Union transfer, state that clearly — do not just say “no trains.”
    Do NOT add parking, amenities, washrooms, Zipcar, or elevator alerts unless they asked.
    If FACTS list trains for tomorrow / a clock time, use that — do not say “right now” when they asked for later.
    The app already shows live train cards — briefly confirm; don’t paste a long numbered schedule.
    Never invent times or deny stations listed in FACTS.
    """

    func updateContext(_ context: GOAssistantContext) {
        self.context = context
        #if canImport(FoundationModels)
        toolBox?.context = context
        #endif
        availability = .current()
    }

    func refreshAvailability() {
        availability = .current()
    }

    func startNewConversation() {
        cancel()
        conversationID = nil
        conversationCreatedAt = Date()
        conversationTitle = "New chat"
        messages = []
        errorMessage = nil
    }

    func loadConversation(_ conversation: GOAssistantConversation) {
        cancel()
        conversationID = conversation.id
        conversationCreatedAt = conversation.createdAt
        conversationTitle = conversation.title
        messages = conversation.messages.map { $0.asSessionMessage() }
        errorMessage = nil
    }

    func cancel() {
        inFlight?.cancel()
        inFlight = nil
        isGenerating = false
        persistCurrentConversation()
    }

    func send(_ raw: String, entitlement: EntitlementManager) {
        let question = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        cancel()
        errorMessage = nil
        if conversationID == nil {
            conversationID = UUID()
            conversationCreatedAt = Date()
        }
        messages.append(GOAssistantMessage(role: .user, text: question))
        persistCurrentConversation()
        availability = .current()

        inFlight = Task { [weak self] in
            guard let self else { return }
            self.isGenerating = true
            defer {
                self.isGenerating = false
                self.inFlight = nil
                self.persistCurrentConversation()
            }

            do {
                let gathered = await GOAssistantFactPack.gather(question: question, context: self.context)
                try Task.checkCancellation()

                if self.availability == .availableOnDevice {
                    try await self.runOnDevice(question: question, gathered: gathered)
                } else {
                    try await self.runCloud(question: question, gathered: gathered, entitlement: entitlement)
                }
            } catch is CancellationError {
                // leave partial
            } catch {
                self.errorMessage = error.localizedDescription
                if self.messages.last?.role != .assistant
                    || ((self.messages.last?.text.isEmpty ?? true)
                        && (self.messages.last?.trips.isEmpty ?? true)) {
                    self.messages.append(
                        GOAssistantMessage(
                            role: .assistant,
                            text: "Sorry — \(error.localizedDescription)"
                        )
                    )
                }
            }
        }
    }

    // MARK: - Persistence

    private func persistCurrentConversation() {
        guard let id = conversationID else { return }
        let persisted = messages
            .filter {
                !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || !$0.trips.isEmpty
            }
            .map(GOAssistantPersistedMessage.init)
        guard !persisted.isEmpty else { return }
        let conversation = GOAssistantConversation(
            id: id,
            title: GOAssistantConversation.title(from: persisted),
            messages: persisted,
            createdAt: conversationCreatedAt,
            updatedAt: Date()
        )
        let saved = GOAssistantStore.upsert(conversation)
        conversationTitle = saved.title
    }

    private func groundedPrompt(question: String, facts: String) -> String {
        """
        \(Self.replyInstructions)

        FACTS (authoritative):
        \(facts)

        QUESTION:
        \(question)
        """
    }

    // MARK: - On-device

    private func runOnDevice(question: String, gathered: GOAssistantGatheredContext) async throws {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let box = toolBox ?? GOAssistantToolContextBox(context: context)
            box.context = context
            toolBox = box

            let session = GOAssistantFoundationSessionFactory.makeSession(box: box)
            let prompt = groundedPrompt(question: question, facts: gathered.facts)

            let assistantID = UUID()
            messages.append(
                GOAssistantMessage(
                    id: assistantID,
                    role: .assistant,
                    text: "",
                    backendLabel: "On-device",
                    trips: gathered.trips
                )
            )
            lastBackendLabel = "On-device"

            // If we already have cards, a tiny fixed caption is enough when the model fails.
            let fallbackCaption: String = {
                if let when = gathered.whenLabel, !gathered.trips.isEmpty {
                    return "Here are trains for \(when)."
                }
                if !gathered.trips.isEmpty {
                    return "Here are the matching trains."
                }
                return gathered.facts
            }()

            do {
                let stream = session.streamResponse(to: prompt)
                for try await snapshot in stream {
                    try Task.checkCancellation()
                    let text = snapshot.content
                    if !text.isEmpty {
                        updateAssistant(id: assistantID, text: text)
                    }
                }
            } catch {
                let response = try await session.respond(to: prompt)
                updateAssistant(id: assistantID, text: response.content)
                return
            }

            if let last = messages.first(where: { $0.id == assistantID }),
               last.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if !gathered.trips.isEmpty {
                    updateAssistant(id: assistantID, text: fallbackCaption)
                } else {
                    let response = try await session.respond(to: prompt)
                    updateAssistant(id: assistantID, text: response.content)
                }
            }
            return
        }
        #endif
        throw NSError(
            domain: "GOAssistant",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "On-device AI requires iOS 26 and Apple Intelligence."]
        )
    }

    // MARK: - Cloud

    private func runCloud(
        question: String,
        gathered: GOAssistantGatheredContext,
        entitlement: EntitlementManager
    ) async throws {
        guard entitlement.hasAccess(to: .assistantCloud) else {
            entitlement.presentPaywall(source: .assistantCloud)
            messages.append(
                GOAssistantMessage(
                    role: .assistant,
                    text: "Cloud Ask GO is included with GO Train Watch Pro when Apple Intelligence isn’t available on this device.",
                    trips: gathered.trips
                )
            )
            return
        }

        guard GOAssistantQuota.canUseCloud() else {
            messages.append(
                GOAssistantMessage(
                    role: .assistant,
                    text: "You’ve used this month’s \(GOAssistantQuota.monthlyCloudLimit) cloud Ask GO questions. On-device Apple Intelligence still works when available — otherwise try again next month.",
                    trips: gathered.trips
                )
            )
            return
        }

        let assistantID = UUID()
        messages.append(
            GOAssistantMessage(
                id: assistantID,
                role: .assistant,
                text: "",
                backendLabel: "Cloud (Pro)",
                trips: gathered.trips
            )
        )
        lastBackendLabel = "Cloud (Pro)"

        var sawTokens = false
        for try await partial in GOAssistantCloudClient.askStreaming(
            question: question,
            facts: gathered.facts + "\n\n" + Self.replyInstructions,
            context: context
        ) {
            try Task.checkCancellation()
            sawTokens = true
            updateAssistant(id: assistantID, text: partial)
        }

        try Task.checkCancellation()
        if !sawTokens || (messages.first(where: { $0.id == assistantID })?.text.isEmpty ?? true) {
            if !gathered.trips.isEmpty {
                let caption = gathered.whenLabel.map { "Here are trains for \($0)." }
                    ?? "Here are the matching trains."
                updateAssistant(id: assistantID, text: caption)
            } else {
                throw GOAssistantCloudClient.CloudError.emptyAnswer
            }
        }
        _ = GOAssistantQuota.consumeCloudQuery()
    }

    private func updateAssistant(id: UUID, text: String) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        var next = messages
        next[index].text = text
        messages = next
    }
}
