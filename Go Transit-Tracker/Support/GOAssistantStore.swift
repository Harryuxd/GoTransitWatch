//
//  GOAssistantStore.swift
//  Go Transit-Tracker
//
//  On-device Ask GO conversation history in the App Group container.
//  Never uploaded — local Codable JSON only.
//

import Foundation

/// One turn in a persisted Ask GO thread.
struct GOAssistantPersistedMessage: Codable, Identifiable, Equatable, Sendable {
    enum Role: String, Codable, Sendable {
        case user
        case assistant
        case system
    }

    let id: UUID
    let role: Role
    var text: String
    var backendLabel: String?
    /// Structured trip cards (same corridor as the answer).
    var trips: [GOAssistantTripAttachment]
    let createdAt: Date

    private enum CodingKeys: String, CodingKey {
        case id, role, text, backendLabel, trips, createdAt
    }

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

    init(_ message: GOAssistantMessage) {
        self.id = message.id
        switch message.role {
        case .user: self.role = .user
        case .assistant: self.role = .assistant
        case .system: self.role = .system
        }
        self.text = message.text
        self.backendLabel = message.backendLabel
        self.trips = message.trips
        self.createdAt = message.createdAt
    }

    /// Older history JSON may omit `trips` — treat as empty.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        role = try c.decode(Role.self, forKey: .role)
        text = try c.decode(String.self, forKey: .text)
        backendLabel = try c.decodeIfPresent(String.self, forKey: .backendLabel)
        trips = try c.decodeIfPresent([GOAssistantTripAttachment].self, forKey: .trips) ?? []
        createdAt = try c.decode(Date.self, forKey: .createdAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(role, forKey: .role)
        try c.encode(text, forKey: .text)
        try c.encodeIfPresent(backendLabel, forKey: .backendLabel)
        try c.encode(trips, forKey: .trips)
        try c.encode(createdAt, forKey: .createdAt)
    }

    func asSessionMessage() -> GOAssistantMessage {
        let role: GOAssistantMessage.Role
        switch self.role {
        case .user: role = .user
        case .assistant: role = .assistant
        case .system: role = .system
        }
        return GOAssistantMessage(
            id: id,
            role: role,
            text: text,
            backendLabel: backendLabel,
            trips: trips,
            createdAt: createdAt
        )
    }
}

/// A saved Ask GO chat thread on this device.
struct GOAssistantConversation: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var title: String
    var messages: [GOAssistantPersistedMessage]
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String = "New chat",
        messages: [GOAssistantPersistedMessage] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.messages = messages
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// Title from the first user question (ChatGPT-style recents).
    static func title(from messages: [GOAssistantPersistedMessage]) -> String {
        let first = messages.first(where: { $0.role == .user })?.text
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !first.isEmpty else { return "New chat" }
        if first.count <= 42 { return first }
        let end = first.index(first.startIndex, offsetBy: 42)
        return String(first[..<end]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    var preview: String {
        messages.last(where: { !$0.text.isEmpty })?.text ?? "No messages yet"
    }
}

/// Loads / saves Ask GO conversations in App Group UserDefaults.
@MainActor
enum GOAssistantStore {
    private static let storageKey = "assistant.conversations.v1"
    /// Soft cap so history stays light on disk.
    private static let maxConversations = 40

    private static var defaults: UserDefaults {
        SharedDefaults.userDefaults()
    }

    static func loadAll() -> [GOAssistantConversation] {
        guard let data = defaults.data(forKey: storageKey) else { return [] }
        do {
            let decoded = try JSONDecoder().decode([GOAssistantConversation].self, from: data)
            return decoded.sorted { $0.updatedAt > $1.updatedAt }
        } catch {
            return []
        }
    }

    static func load(id: UUID) -> GOAssistantConversation? {
        loadAll().first { $0.id == id }
    }

    @discardableResult
    static func upsert(_ conversation: GOAssistantConversation) -> GOAssistantConversation {
        var all = loadAll().filter { $0.id != conversation.id }
        var next = conversation
        next.title = GOAssistantConversation.title(from: next.messages)
        next.updatedAt = Date()
        all.insert(next, at: 0)
        if all.count > maxConversations {
            all = Array(all.prefix(maxConversations))
        }
        persist(all)
        return next
    }

    static func delete(id: UUID) {
        let all = loadAll().filter { $0.id != id }
        persist(all)
    }

    static func deleteAll() {
        defaults.removeObject(forKey: storageKey)
    }

    private static func persist(_ conversations: [GOAssistantConversation]) {
        do {
            let data = try JSONEncoder().encode(conversations)
            defaults.set(data, forKey: storageKey)
        } catch {
            // Best-effort local cache — ignore encode failures.
        }
    }
}
