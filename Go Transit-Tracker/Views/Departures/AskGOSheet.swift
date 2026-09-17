//
//  AskGOSheet.swift
//  Go Transit-Tracker
//
//  Ask GO chat sheet — Flighty dark + lime, Mobbin-inspired AI chat patterns.
//  Route answers embed live GoTripCards (same as Trips). Typing uses a three-
//  circle bounce loader; keyboard return is Send with text, Done when empty.
//  Conversations persist on-device via GOAssistantStore.
//
//  Mobbin refs:
//  https://mobbin.com/screens/be5b6790-060a-41f9-a4ff-7064c91603ca (ChatGPT empty)
//  https://mobbin.com/screens/6898f401-bd94-4a32-a35b-e1d73349bd81 (ChatGPT history)
//  https://mobbin.com/screens/ee1e917d-a154-4906-9a22-d2897a54b3cb (Spotify AI send)
//  https://mobbin.com/screens/7d36cdb1-6c49-4cd5-8c9b-3fbd3829bb5d (Copilot chips)
//

import SwiftUI

struct AskGOSheet: View {
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @StateObject private var session = GOAssistantSession()
    @State private var draft = ""
    @State private var showHistory = false
    /// Trip detail opened from an embedded GoTripCard in chat.
    @State private var detailTrip: AskGOTripDetail?
    @FocusState private var isComposerFocused: Bool

    let context: GOAssistantContext

    /// Lightweight wrapper so we can present TripDetailView from a chat card.
    private struct AskGOTripDetail: Identifiable {
        let id: String
        let trip: GoViewModel.GoTrip
        let from: GOStation
        let to: GOStation
    }

    private struct PromptSuggestion: Identifiable {
        let id = UUID()
        let title: String
        let subtitle: String
        var prompt: String { "\(title) \(subtitle)" }
    }

    private let suggestions: [PromptSuggestion] = [
        PromptSuggestion(title: "Nearest station", subtitle: "Where am I?"),
        PromptSuggestion(title: "Next trains", subtitle: "to Union"),
        PromptSuggestion(title: "Parking", subtitle: "at Brampton GO"),
        PromptSuggestion(title: "Service alerts", subtitle: "on my corridor"),
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                Color.ink.ignoresSafeArea()

                VStack(spacing: 0) {
                    compactStatusBar
                    messageList
                    composerBlock
                }
            }
            .navigationTitle(session.conversationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.lime)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if session.isGenerating {
                        Button("Stop") { session.cancel() }
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.paper.opacity(0.65))
                    }
                    Button {
                        showHistory = true
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.paper.opacity(0.85))
                    }
                    .accessibilityLabel("Chat history")

                    Button {
                        session.startNewConversation()
                        draft = ""
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.paper.opacity(0.85))
                    }
                    .accessibilityLabel("New chat")
                }
            }
            .toolbarBackground(Color.ink, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showHistory) {
            AskGOHistorySheet(
                onSelect: { conversation in
                    session.loadConversation(conversation)
                    showHistory = false
                },
                onDelete: { id in
                    GOAssistantStore.delete(id: id)
                    if session.conversationID == id {
                        session.startNewConversation()
                    }
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $detailTrip) { item in
            NavigationStack {
                ShellTripDetailView(trip: item.trip, from: item.from, to: item.to)
            }
            .environmentObject(settings)
            .environmentObject(entitlementManager)
            .preferredColorScheme(.dark)
        }
        .sheet(item: $entitlementManager.presentedPaywallSource) { source in
            ProPaywallView(source: source)
                .environmentObject(entitlementManager)
                .presentationDetents([.fraction(0.95)])
                .presentationDragIndicator(.visible)
        }
        .onAppear {
            session.updateContext(context)
            session.refreshAvailability()
        }
        .onChange(of: context.fromCode) { _, _ in session.updateContext(context) }
        .onChange(of: context.toCode) { _, _ in session.updateContext(context) }
        .onDisappear {
            // Flush any in-progress stream text when the sheet closes.
            session.cancel()
        }
    }

    /// Slim disclosure strip (Spotify AI / One) — not a heavy banner.
    private var compactStatusBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.lime)
            Text(session.availability.shortLabel)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.paper.opacity(0.75))
            if session.availability.backend == .cloud {
                Text("·")
                    .foregroundStyle(Color.paper.opacity(0.35))
                Text("\(GOAssistantQuota.remainingCloudQueries()) left this month")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.45))
            }
            Spacer(minLength: 0)
            Text("Saved on device")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.paper.opacity(0.35))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.elevatedInk.opacity(0.55))
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if session.messages.isEmpty {
                        emptyState
                            .padding(.top, 28)
                    } else {
                        ForEach(session.messages) { message in
                            bubble(message)
                                .id(message.id)
                        }
                    }
                    Color.clear.frame(height: 8).id("askGOBottom")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: session.messages) { _, _ in
                proxy.scrollTo("askGOBottom", anchor: .bottom)
            }
        }
    }

    /// ChatGPT / MLS-style empty hero + prompt cards.
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Ask GO")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.paper)
                Text("Get the next train, a better boarding stop, or what’s delayed — grounded in live GO data.")
                    .font(.system(size: 15, weight: .regular, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(suggestions) { item in
                        Button {
                            draft = item.prompt
                            send()
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title)
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color.paper)
                                Text(item.subtitle)
                                    .font(.system(size: 13, weight: .regular, design: .rounded))
                                    .foregroundStyle(Color.paper.opacity(0.45))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 14)
                            .frame(width: 168, alignment: .leading)
                            .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(Color.paper.opacity(0.08), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bubble(_ message: GOAssistantMessage) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.role == .user {
                Spacer(minLength: 48)
            } else {
                // Soft GO mark — Dyson / One assistant avatar cue, Flighty lime.
                ZStack {
                    Circle()
                        .fill(Color.lime.opacity(0.15))
                        .frame(width: 28, height: 28)
                    Image(systemName: "tram.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.lime)
                }
                .accessibilityHidden(true)
            }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 8) {
                if let label = message.backendLabel, message.role == .assistant, showsBackendLabel(message) {
                    Text(label)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.paper.opacity(0.35))
                }

                // Live train cards first — same GoTripCard as Trips / Map.
                if message.role == .assistant, !message.trips.isEmpty {
                    tripCards(for: message)
                }

                if showsTypingIndicator(for: message) {
                    AskGOTypingIndicator()
                        .padding(.horizontal, 14)
                        .padding(.vertical, 14)
                        .background(bubbleBackground(for: message), in: bubbleShape(for: message))
                        .accessibilityLabel("Ask GO is responding")
                } else if showsTextBubble(message) {
                    Text(message.text)
                        .font(.system(size: 16, weight: .regular, design: .rounded))
                        .foregroundStyle(message.role == .user ? Color.ink : Color.paper)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(bubbleBackground(for: message), in: bubbleShape(for: message))
                        .animation(nil, value: message.text)
                }
            }
            .frame(maxWidth: message.role == .assistant ? .infinity : nil, alignment: .leading)

            if message.role != .user {
                Spacer(minLength: 12)
            }
        }
    }

    @ViewBuilder
    private func tripCards(for message: GOAssistantMessage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(message.trips) { attachment in
                if let from = GOStation.station(forStopCode: attachment.fromCode),
                   let to = GOStation.station(forStopCode: attachment.toCode) {
                    let trip = attachment.asGoTrip()
                    GoTripCard(
                        trip: trip,
                        from: from,
                        to: to,
                        routeFare: nil,
                        allowsExpansion: true,
                        isHero: false,
                        onOpenTripDetail: {
                            detailTrip = AskGOTripDetail(
                                id: attachment.id,
                                trip: trip,
                                from: from,
                                to: to
                            )
                        }
                    )
                }
            }
        }
    }

    /// True while the assistant bubble is waiting / looking up — show circles instead of “…” .
    /// Cards can already be visible; typing still shows until caption text arrives.
    private func showsTypingIndicator(for message: GOAssistantMessage) -> Bool {
        guard message.role == .assistant, session.isGenerating else { return false }
        let trimmed = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "Looking up GO data…"
    }

    private func showsTextBubble(_ message: GOAssistantMessage) -> Bool {
        !showsTypingIndicator(for: message)
            && !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func showsBackendLabel(_ message: GOAssistantMessage) -> Bool {
        showsTextBubble(message) || !message.trips.isEmpty
    }

    private func bubbleBackground(for message: GOAssistantMessage) -> Color {
        message.role == .user ? Color.lime : Color.elevatedInk
    }

    private func bubbleShape(for message: GOAssistantMessage) -> UnevenRoundedRectangle {
        // Slight speech-corner like Alexa / Character AI — still soft Flighty radii.
        if message.role == .user {
            return UnevenRoundedRectangle(
                topLeadingRadius: 18,
                bottomLeadingRadius: 18,
                bottomTrailingRadius: 6,
                topTrailingRadius: 18,
                style: .continuous
            )
        }
        return UnevenRoundedRectangle(
            topLeadingRadius: 18,
            bottomLeadingRadius: 6,
            bottomTrailingRadius: 18,
            topTrailingRadius: 18,
            style: .continuous
        )
    }

    /// Spotify-style pill composer + lime circular send.
    private var composerBlock: some View {
        VStack(spacing: 8) {
            if !session.messages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions.prefix(3)) { item in
                            Button {
                                draft = item.prompt
                                send()
                            } label: {
                                Text(item.title)
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(Color.paper.opacity(0.8))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color.elevatedInk, in: Capsule())
                                    .overlay(Capsule().stroke(Color.paper.opacity(0.1), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .disabled(session.isGenerating)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }

            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.lime.opacity(0.9))

                    TextField("Ask about your ride…", text: $draft)
                        .font(.system(size: 16, weight: .regular, design: .rounded))
                        .foregroundStyle(Color.paper)
                        .focused($isComposerFocused)
                        // Single-line field: Return dismisses keyboard (no Done checkmark).
                        // Send only via the lime arrow button.
                        .submitLabel(.return)
                        .onSubmit {
                            isComposerFocused = false
                        }
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(Color.elevatedInk, in: Capsule())
                .overlay(Capsule().stroke(Color.paper.opacity(0.1), lineWidth: 1))

                Button {
                    send()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(canSend ? Color.ink : Color.paper.opacity(0.35))
                        .frame(width: 44, height: 44)
                        .background(canSend ? Color.lime : Color.elevatedInk, in: Circle())
                }
                .disabled(!canSend)
                .accessibilityLabel("Send")
            }
            .padding(.horizontal, 16)

            Text("Answers use live GO data. Chats stay on this iPhone.")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.paper.opacity(0.32))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
        }
        .padding(.top, 8)
        .background(
            Color.ink
                .shadow(color: .black.opacity(0.35), radius: 16, y: -4)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private var hasDraftText: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canSend: Bool {
        hasDraftText && !session.isGenerating
    }

    private func send() {
        let text = draft
        draft = ""
        session.send(text, entitlement: entitlementManager)
    }
}

// MARK: - Typing indicator (three bouncing circles)

/// Classic chat “typing” loader — three circles that pulse while Ask GO prepares a reply.
struct AskGOTypingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let circleCount = 3
    private let circleSize: CGFloat = 7
    private let spacing: CGFloat = 5

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1.0 : 1.0 / 30.0, paused: false)) { context in
            HStack(spacing: spacing) {
                ForEach(0..<circleCount, id: \.self) { index in
                    Circle()
                        .fill(Color.paper.opacity(opacity(for: index, at: context.date)))
                        .frame(width: circleSize, height: circleSize)
                        .scaleEffect(scale(for: index, at: context.date))
                        .offset(y: yOffset(for: index, at: context.date))
                }
            }
            .frame(height: 18)
        }
    }

    /// Staggered sine wave so each circle peaks in turn.
    private func phase(for index: Int, at date: Date) -> Double {
        if reduceMotion { return 0.5 }
        let period: TimeInterval = 0.9
        let t = date.timeIntervalSinceReferenceDate
        let offset = Double(index) * (period / Double(circleCount))
        return (sin((t - offset) / period * 2 * .pi) + 1) / 2
    }

    private func scale(for index: Int, at date: Date) -> CGFloat {
        0.72 + CGFloat(phase(for: index, at: date)) * 0.45
    }

    private func opacity(for index: Int, at date: Date) -> Double {
        0.28 + phase(for: index, at: date) * 0.55
    }

    private func yOffset(for index: Int, at date: Date) -> CGFloat {
        if reduceMotion { return 0 }
        return -CGFloat(phase(for: index, at: date)) * 3.5
    }
}

// MARK: - History (ChatGPT Recents)

/// On-device conversation list — pick a thread or swipe to delete.
struct AskGOHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var conversations: [GOAssistantConversation] = []

    var onSelect: (GOAssistantConversation) -> Void
    var onDelete: (UUID) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if conversations.isEmpty {
                    ContentUnavailableView(
                        "No saved chats",
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text("Ask GO conversations are saved on this device after your first message.")
                    )
                } else {
                    List {
                        Section {
                            ForEach(conversations) { conversation in
                                Button {
                                    onSelect(conversation)
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(conversation.title)
                                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                                            .foregroundStyle(Color.paper)
                                            .lineLimit(1)
                                        Text(conversation.preview)
                                            .font(.system(size: 13, weight: .regular, design: .rounded))
                                            .foregroundStyle(Color.paper.opacity(0.45))
                                            .lineLimit(2)
                                        Text(conversation.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.system(size: 11, weight: .medium, design: .rounded))
                                            .foregroundStyle(Color.paper.opacity(0.3))
                                    }
                                    .padding(.vertical, 4)
                                }
                                .listRowBackground(Color.elevatedInk)
                            }
                            .onDelete { indexSet in
                                for index in indexSet {
                                    let id = conversations[index].id
                                    onDelete(id)
                                }
                                conversations = GOAssistantStore.loadAll()
                            }
                        } header: {
                            Text("Recents")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(Color.paper.opacity(0.5))
                                .textCase(nil)
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .background(Color.ink)
                }
            }
            .background(Color.ink.ignoresSafeArea())
            .navigationTitle("Chat history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Color.lime)
                }
            }
            .toolbarBackground(Color.ink, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            conversations = GOAssistantStore.loadAll()
        }
    }
}
