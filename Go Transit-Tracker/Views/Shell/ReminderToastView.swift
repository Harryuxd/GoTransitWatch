//
//  ReminderToastView.swift
//  Go Transit-Tracker
//
//  Transient glass-capsule toast (same look as the tab-bar toasts in
//  ShellAddedToMyTrainsToast.swift). Use `.shellToast($toast)` to show it.
//

import SwiftUI

struct ReminderToastView: View {
    let toast: ReminderToast

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.style == .success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(toast.style == .success ? ShellTheme.onTime : Color.red)

            Text(toast.message)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .shellGlassCapsule()
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(toast.message)
    }
}

private struct ShellToastModifier: ViewModifier {
    @Binding var toast: ReminderToast?
    let bottomPadding: CGFloat

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let toast {
                    ReminderToastView(toast: toast)
                        .padding(.horizontal, ShellTheme.horizontalPadding)
                        .padding(.bottom, bottomPadding)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .onTapGesture { dismiss(toast.id) }
                }
            }
            .animation(.easeInOut(duration: 0.28), value: toast?.id)
            .task(id: toast?.id) {
                guard let toast else { return }
                UIAccessibility.post(notification: .announcement, argument: toast.message)
                try? await Task.sleep(for: .seconds(toast.style == .error ? 5 : 3))
                guard !Task.isCancelled else { return }
                dismiss(toast.id)
            }
    }

    private func dismiss(_ id: UUID) {
        if toast?.id == id { toast = nil }
    }
}

extension View {
    /// Bottom glass toast that fades in, auto-dismisses (3s, errors 5s) and clears on tap.
    func shellToast(_ toast: Binding<ReminderToast?>, bottomPadding: CGFloat = 96) -> some View {
        modifier(ShellToastModifier(toast: toast, bottomPadding: bottomPadding))
    }
}
