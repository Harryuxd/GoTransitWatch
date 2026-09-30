//
//  FeatureRequestService.swift
//  Go Transit-Tracker
//
//  Manages anonymous authentication, Firestore data sync, upvoting,
//  and instant Discord webhook notifications for feature requests.
//

import Foundation
import SwiftUI
import Combine
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

@MainActor
final class FeatureRequestService: ObservableObject {
    static let shared = FeatureRequestService()

    @Published private(set) var requests: [FeatureRequest] = []
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var errorMessage: String? = nil
    @Published private(set) var currentUserId: String = ""

    private var listenerRegistration: ListenerRegistration?
    private lazy var db = Firestore.firestore()

    // Discord Webhook for instant notification into private #feature-requests channel
    private let discordWebhookURL = URL(string: "https://discord.com/api/webhooks/1554968885286146208/lcsO3glvz7L2IGx55e4tWAa-wxm9XEM9qJk6ZWEvaIhtFh_V-aaRs93mVBujGNyJZKdW")!

    private init() {
        configureFirebaseIfNeeded()
    }

    deinit {
        listenerRegistration?.remove()
    }

    // MARK: - Firebase Setup & Anonymous Auth

    func configureFirebaseIfNeeded() {
        if FirebaseApp.app() == nil {
            FirebaseApp.configure()
        }
    }

    func ensureAnonymousAuth() async {
        configureFirebaseIfNeeded()

        if let existing = Auth.auth().currentUser {
            self.currentUserId = existing.uid
            return
        }

        do {
            let result = try await Auth.auth().signInAnonymously()
            self.currentUserId = result.user.uid
        } catch {
            print("[FeatureRequestService] Anonymous sign-in error: \(error.localizedDescription)")
            self.errorMessage = "Unable to connect anonymously. Please try again."
        }
    }

    // MARK: - Real-time Firestore Listener

    func startListening() {
        configureFirebaseIfNeeded()
        guard listenerRegistration == nil else { return }

        isLoading = requests.isEmpty
        errorMessage = nil

        Task {
            await ensureAnonymousAuth()
            attachFirestoreListener()
        }
    }

    private func attachFirestoreListener() {
        guard listenerRegistration == nil else { return }

        let query = db.collection("feature_requests")
            .order(by: "upvoteCount", descending: true)

        listenerRegistration = query.addSnapshotListener { [weak self] snapshot, error in
            guard let self else { return }
            self.isLoading = false

            if let error {
                print("[FeatureRequestService] Snapshot error: \(error.localizedDescription)")
                self.errorMessage = error.localizedDescription
                self.listenerRegistration?.remove()
                self.listenerRegistration = nil
                return
            }

            guard let documents = snapshot?.documents else { return }

            self.requests = documents.compactMap { doc -> FeatureRequest? in
                let data = doc.data()
                let title = data["title"] as? String ?? ""
                let details = data["details"] as? String ?? ""
                let upvoteCount = data["upvoteCount"] as? Int ?? 0
                let statusRaw = data["status"] as? String ?? FeatureRequestStatus.underReview.rawValue
                let status = FeatureRequestStatus(rawValue: statusRaw) ?? .underReview
                let timestamp = (data["createdAt"] as? Timestamp)?.dateValue() ?? Date()
                let authorId = data["authorId"] as? String ?? ""
                let voterIds = data["voterIds"] as? [String] ?? []

                guard !title.isEmpty else { return nil }

                return FeatureRequest(
                    id: doc.documentID,
                    title: title,
                    details: details,
                    upvoteCount: upvoteCount,
                    status: status,
                    createdAt: timestamp,
                    authorId: authorId,
                    voterIds: voterIds
                )
            }
        }
    }

    func stopListening() {
        listenerRegistration?.remove()
        listenerRegistration = nil
    }

    // MARK: - Upvoting

    func toggleUpvote(for request: FeatureRequest) {
        guard let docId = request.id, !currentUserId.isEmpty else { return }

        let alreadyVoted = request.isVoted(by: currentUserId)
        ShellHaptics.mediumImpact()

        // Optimistic UI update
        if let index = requests.firstIndex(where: { $0.id == docId }) {
            var updated = requests[index]
            if alreadyVoted {
                updated.voterIds.removeAll(where: { $0 == self.currentUserId })
                updated.upvoteCount = max(0, updated.upvoteCount - 1)
            } else {
                updated.voterIds.append(self.currentUserId)
                updated.upvoteCount += 1
            }
            requests[index] = updated
        }

        let ref = db.collection("feature_requests").document(docId)
        if alreadyVoted {
            ref.updateData([
                "voterIds": FieldValue.arrayRemove([currentUserId]),
                "upvoteCount": FieldValue.increment(Int64(-1))
            ]) { error in
                if let error {
                    print("[FeatureRequestService] Failed to remove upvote: \(error)")
                }
            }
        } else {
            ref.updateData([
                "voterIds": FieldValue.arrayUnion([currentUserId]),
                "upvoteCount": FieldValue.increment(Int64(1))
            ]) { error in
                if let error {
                    print("[FeatureRequestService] Failed to add upvote: \(error)")
                }
            }
        }
    }

    // MARK: - Submit New Feature Request

    func submitRequest(title: String, details: String) async throws {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanTitle.isEmpty else { return }

        if currentUserId.isEmpty {
            await ensureAnonymousAuth()
        }

        let payload: [String: Any] = [
            "title": cleanTitle,
            "details": cleanDetails,
            "upvoteCount": 1,
            "status": FeatureRequestStatus.underReview.rawValue,
            "createdAt": FieldValue.serverTimestamp(),
            "authorId": currentUserId,
            "voterIds": [currentUserId]
        ]

        let docRef = try await db.collection("feature_requests").addDocument(data: payload)

        // Optimistically insert into local requests list immediately
        let newRequest = FeatureRequest(
            id: docRef.documentID,
            title: cleanTitle,
            details: cleanDetails,
            upvoteCount: 1,
            status: .underReview,
            createdAt: Date(),
            authorId: currentUserId,
            voterIds: [currentUserId]
        )
        if !self.requests.contains(where: { $0.id == docRef.documentID }) {
            self.requests.insert(newRequest, at: 0)
        }

        // Ensure listener is running
        if listenerRegistration == nil {
            attachFirestoreListener()
        }

        // Dispatch instant Discord notification
        await sendDiscordNotification(
            title: cleanTitle,
            details: cleanDetails,
            requestId: docRef.documentID
        )
    }

    // MARK: - Delete Request (Author Only)

    func deleteRequest(_ request: FeatureRequest) async throws {
        guard let docId = request.id, !currentUserId.isEmpty, request.authorId == currentUserId else { return }
        ShellHaptics.heavyImpact()

        // Optimistically remove from local array
        requests.removeAll(where: { $0.id == docId })

        try await db.collection("feature_requests").document(docId).delete()

        // Send Discord notification
        await sendDiscordDeletionNotification(title: request.title, requestId: docId)
    }

    private func sendDiscordDeletionNotification(title: String, requestId: String) async {
        let isoTimestamp = ISO8601DateFormatter().string(from: Date())

        let embed: [String: Any] = [
            "title": "🗑️ Feature Request Deleted",
            "description": "**\(title)** was removed by its author.",
            "color": 15158332, // Red
            "footer": [
                "text": "GO Transit Tracker • Deleted by Author (ID: \(requestId.prefix(8)))"
            ],
            "timestamp": isoTimestamp
        ]

        let discordPayload: [String: Any] = [
            "username": "GO Transit Tracker",
            "embeds": [embed]
        ]

        guard let jsonData = try? JSONSerialization.data(withJSONObject: discordPayload) else { return }

        var request = URLRequest(url: discordWebhookURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = jsonData

        _ = try? await URLSession.shared.data(for: request)
    }

    // MARK: - Discord Notification

    private func sendDiscordNotification(title: String, details: String, requestId: String) async {
        let isoTimestamp = ISO8601DateFormatter().string(from: Date())

        var fields: [[String: Any]] = [
            [
                "name": "Title",
                "value": title,
                "inline": false
            ]
        ]

        if !details.isEmpty {
            fields.append([
                "name": "Description",
                "value": details,
                "inline": false
            ])
        }

        fields.append(contentsOf: [
            [
                "name": "Status",
                "value": "⏳ Under Review",
                "inline": true
            ],
            [
                "name": "Initial Upvotes",
                "value": "🔺 1",
                "inline": true
            ]
        ])

        let embed: [String: Any] = [
            "title": "💡 New Feature Request Submitted",
            "color": 39372, // 0x00994C GO Transit Green
            "fields": fields,
            "footer": [
                "text": "GO Transit Tracker • Anonymous In-App Request (ID: \(requestId.prefix(8)))"
            ],
            "timestamp": isoTimestamp
        ]

        let discordPayload: [String: Any] = [
            "username": "GO Transit Tracker",
            "embeds": [embed]
        ]

        guard let jsonData = try? JSONSerialization.data(withJSONObject: discordPayload) else { return }

        var request = URLRequest(url: discordWebhookURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = jsonData

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) {
                print("[FeatureRequestService] Discord notification sent successfully.")
            } else {
                print("[FeatureRequestService] Discord notification returned non-2xx status.")
            }
        } catch {
            print("[FeatureRequestService] Failed to send Discord notification: \(error.localizedDescription)")
        }
    }
}
