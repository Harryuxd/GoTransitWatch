import SwiftUI

/// Shared upgrade CTA so schedule previews and trip details use the same native control.
struct ShellGetProButton: View {
    let action: () -> Void

    var body: some View {
        styledButton
            .buttonBorderShape(.capsule)
            .controlSize(.regular)
            .tint(Color("ProGreen"))
            .accessibilityLabel("Get GO transit watch Pro")
    }

    @ViewBuilder
    private var styledButton: some View {
        if #available(iOS 26.0, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.borderedProminent)
        }
    }

    private var button: some View {
        Button(action: action) {
            Label("Get Pro", systemImage: "sparkles")
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
        }
    }
}
