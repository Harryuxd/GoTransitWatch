//
//  ReminderToastView.swift
//  Go Transit-Tracker
//
//  Transient pill toast confirming reminder set/cancelled.
//

import SwiftUI

struct ReminderToastView: View {
    let toast: ReminderToast

    private var backgroundColor: Color {
        switch toast.style {
        case .success:
            return Color.lime
        case .error:
            return Color.black.opacity(0.85)
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.style == .success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 12, weight: .bold))
            Text(toast.message)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(2)
        }
        .foregroundStyle(toast.style == .success ? Color.ink : Color.paper)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(backgroundColor)
        .clipShape(Capsule())
        .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 2)
    }
}
