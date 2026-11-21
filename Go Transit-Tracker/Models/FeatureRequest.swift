//
//  FeatureRequest.swift
//  Go Transit-Tracker
//
//  Anonymous in-app feature requests with upvoting.
//

import Foundation
import SwiftUI
import FirebaseFirestore

enum FeatureRequestStatus: String, Codable, CaseIterable, Identifiable {
    case underReview = "under_review"
    case planned = "planned"
    case inProgress = "in_progress"
    case completed = "completed"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .underReview: return String(localized: "Under Review")
        case .planned: return String(localized: "Planned")
        case .inProgress: return String(localized: "In Progress")
        case .completed: return String(localized: "Completed")
        }
    }

    var icon: String {
        switch self {
        case .underReview: return "hourglass"
        case .planned: return "sparkles"
        case .inProgress: return "hammer.fill"
        case .completed: return "checkmark.circle.fill"
        }
    }

    var badgeForeground: Color {
        switch self {
        case .underReview: return ShellTheme.secondaryText
        case .planned: return Color.blue
        case .inProgress: return Color.orange
        case .completed: return ShellTheme.onTime
        }
    }

    var badgeBackground: Color {
        badgeForeground.opacity(0.12)
    }
}

struct FeatureRequest: Identifiable, Codable, Hashable {
    @DocumentID var id: String?
    var title: String
    var details: String
    var upvoteCount: Int
    var status: FeatureRequestStatus
    var createdAt: Date
    var authorId: String
    var voterIds: [String]

    init(
        id: String? = nil,
        title: String,
        details: String,
        upvoteCount: Int = 1,
        status: FeatureRequestStatus = .underReview,
        createdAt: Date = Date(),
        authorId: String,
        voterIds: [String] = []
    ) {
        self.id = id
        self.title = title
        self.details = details
        self.upvoteCount = upvoteCount
        self.status = status
        self.createdAt = createdAt
        self.authorId = authorId
        self.voterIds = voterIds
    }

    func isVoted(by userId: String) -> Bool {
        voterIds.contains(userId)
    }

    var relativeTime: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: createdAt, relativeTo: Date())
    }
}
