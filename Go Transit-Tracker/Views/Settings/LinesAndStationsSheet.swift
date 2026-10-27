import SwiftUI

/// The onboarding lines & stations picker, reopened from Settings.
struct LinesAndStationsSheet: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.shellPaneClose) private var paneClose
    @AppStorage("notifications.serviceAlerts", store: SharedDefaults.userDefaults()) private var serviceAlerts = true

    /// Picks save as they're tapped; this is what was saved when the screen opened.
    @State private var initialSelection: Selection?

    private struct Selection: Equatable {
        let lines: Set<String>
        let stations: Set<String>
    }

    private var currentSelection: Selection {
        Selection(lines: Set(settings.favoriteLineCodes), stations: Set(settings.favoriteStationCodes))
    }

    private var hasChanges: Bool {
        initialSelection.map { $0 != currentSelection } ?? false
    }

    var body: some View {
        NavigationStack {
            OnboardingFavouritesPage()
                .environmentObject(StationCatalog.shared)
                // The sheet is narrow even on iPad, so use the phone-sized title and width.
                .environment(\.horizontalSizeClass, .compact)
                .toolbar(.hidden, for: .navigationBar)
        }
        .overlay(alignment: .bottomTrailing) { doneButton }
        .overlay(alignment: .topLeading) {
            // The pane can't be swiped away, so it gets a close button for leaving unchanged.
            if let paneClose {
                ShellPaneCloseButton(action: paneClose)
                    .padding(.leading, ShellTheme.horizontalPadding)
                    .padding(.top, ShellTheme.sheetHeaderTopPadding)
            }
        }
        .onAppear { if initialSelection == nil { initialSelection = currentSelection } }
        .onChange(of: settings.favoriteLineCodes.count + settings.favoriteStationCodes.count) { _, count in
            // Picking something means the rider wants these alerts again.
            if count > 0 { serviceAlerts = true }
        }
    }

    /// Floating confirm, enabled once the picks differ from when the screen opened.
    private var doneButton: some View {
        Button {
            ShellHaptics.selection()
            if let paneClose { paneClose() } else { dismiss() }
        } label: {
            Group {
                if hasChanges {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.white)
                        .frame(width: 56, height: 56)
                        .background(ShellTheme.accent, in: Circle())
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                } else {
                    // Same glass as the other floating buttons, so it's visible but clearly off.
                    Image(systemName: "checkmark")
                        .foregroundStyle(ShellTheme.tertiaryText)
                        .frame(width: 56, height: 56)
                        .shellGlassCircle()
                }
            }
            .font(.system(size: 20, weight: .bold))
        }
        .buttonStyle(.plain)
        .disabled(!hasChanges)
        .animation(.easeInOut(duration: 0.2), value: hasChanges)
        .padding(.trailing, 24)
        .padding(.bottom, 24)
        .accessibilityLabel("Done")
    }
}
