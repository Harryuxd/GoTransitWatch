import SwiftUI

/// A quiet empty state with a raised symbol tile and room for multiline copy.
struct ShellEmptyState: View {
    let symbol: String
    let title: Text
    let message: Text

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: 17, style: .continuous)

        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText.opacity(0.82))
                .shadow(color: .black.opacity(0.15), radius: 3, y: 2)
                .frame(width: 56, height: 56)
                .background(ShellTheme.fieldBackground, in: tile)
                .overlay { tile.strokeBorder(ShellTheme.cardBorder, lineWidth: 1) }
                .accessibilityHidden(true)

            VStack(spacing: 6) {
                title
                    .font(.headline)
                    .foregroundStyle(ShellTheme.primaryText)

                message
                    .font(.subheadline)
                    .foregroundStyle(ShellTheme.secondaryText)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}
