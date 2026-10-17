//
//  FeatureRequestService.swift
//  Go Transit-Tracker
//
//  Manages anonymous authentication, Firestore data sync, and upvoting
//  for feature requests.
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

    private init() {
        configureFirebaseIfNeeded()
    }

    deinit {
        listenerRegistration?.remove()
    }

    // MARK: - Firebase Setup & Anonymous Auth

    func configureFirebaseIfNeeded() {
        FirebaseBootstrap.configureIfNeeded()
    }

    func ensureAnonymousAuth() async {
        configureFirebaseIfNeeded()

        if let existing = Auth.auth().currentUser {
            setCurrentUser(existing.uid)
            return
        }

        do {
            let result = try await Auth.auth().signInAnonymously()
            setCurrentUser(result.user.uid)
        } catch {
            print("[FeatureRequestService] Anonymous sign-in error: \(error.localizedDescription)")
            self.errorMessage = "Unable to connect anonymously. Please try again."
        }
    }

    private func setCurrentUser(_ userId: String) {
        currentUserId = userId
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
    }

    // MARK: - Delete Request (Author Only)

    func deleteRequest(_ request: FeatureRequest) async throws {
        guard let docId = request.id, !currentUserId.isEmpty, request.authorId == currentUserId else { return }
        ShellHaptics.heavyImpact()

        // Optimistically remove from local array
        requests.removeAll(where: { $0.id == docId })

        try await db.collection("feature_requests").document(docId).delete()
    }
}
