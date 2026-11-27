import SwiftUI

/// Below the rows while other sources are still searching, so a short board
/// never reads as the final answer.
struct ShellSearchFindingMoreRow: View {
    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text("Finding more trips…", comment: "Row below search results while more trips are still loading")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(ShellTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

/// A short board where a source failed or timed out: say so, and offer a fresh search.
struct ShellSearchFewerTripsNote: View {
    let onRetry: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Fewer trips than usual", comment: "Note title when a search ends with few trips because a schedule source failed")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                Text("GO's schedule didn't fully load. There may be more trips.",
                     comment: "Note body when a search ends with few trips because a schedule source failed or timed out. Keep 'GO' untranslated.")
                    .font(.system(size: 13))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                ShellHaptics.selection()
                onRetry()
            } label: {
                Text("Retry", comment: "Button that searches again, bypassing cached results")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(ShellTheme.fieldBackground, in: Capsule())
            }
            .buttonStyle(.plain)
            .foregroundStyle(ShellTheme.primaryText)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.vertical, 12)
    }
}

#Preview("Finding more") {
    ShellSearchFindingMoreRow()
}

#Preview("Fewer trips") {
    ShellSearchFewerTripsNote {}
}
