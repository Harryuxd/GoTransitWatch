import MessageUI
import SwiftUI
import UIKit

/// A support email with the rider's diagnostics log attached as a .txt file.
struct SupportMail: Identifiable {
    static let recipient = "harryux@outlook.com"
    static let attachmentName = "go-transit-watch-diagnostics.txt"

    let id = UUID()
    let subject: String
    /// Prompt shown above the space the rider types into.
    let prompt: String
    /// Extra lines appended under the rider's message (trip details, etc.).
    var context: [String] = []

    var body: String {
        let device = UIDevice.current
        let footer = context + [
            "App: \(AppBranding.displayName) \(AppBranding.versionAndBuild)",
            "Device: \(device.model) · iOS \(device.systemVersion)",
        ]
        return """
        \(prompt)



        ---
        Diagnostics are attached (\(Self.attachmentName)) to help us investigate.
        \(footer.joined(separator: "\n"))
        """
    }

    var attachment: Data { Data(DiagnosticsStore.shared.exportText().utf8) }

    var mailtoURL: URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = Self.recipient
        components.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "body", value: body.replacingOccurrences(
                of: "Diagnostics are attached (\(Self.attachmentName))",
                with: "Diagnostics were copied to your clipboard. Please paste them below"
            )),
        ]
        return components.url
    }
}

extension View {
    /// Presents Mail with the diagnostics attached. Without a Mail account (e.g. Gmail-only
    /// riders) attachments aren't possible, so it opens a mailto: draft and copies the log.
    func supportMailComposer(item: Binding<SupportMail?>) -> some View {
        modifier(SupportMailComposerModifier(item: item))
    }
}

private struct SupportMailComposerModifier: ViewModifier {
    @Binding var item: SupportMail?
    @Environment(\.openURL) private var openURL
    @State private var composing: SupportMail?

    func body(content: Content) -> some View {
        content
            .onChange(of: item?.id) { _, _ in
                guard let mail = item else { return }
                item = nil
                if MFMailComposeViewController.canSendMail() {
                    composing = mail
                } else if let url = mail.mailtoURL {
                    UIPasteboard.general.string = DiagnosticsStore.shared.exportText()
                    openURL(url)
                }
            }
            .sheet(item: $composing) { mail in
                MailComposeView(mail: mail)
                    .ignoresSafeArea()
            }
    }
}

private struct MailComposeView: UIViewControllerRepresentable {
    let mail: SupportMail
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: { dismiss() }) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients([SupportMail.recipient])
        controller.setSubject(mail.subject)
        controller.setMessageBody(mail.body, isHTML: false)
        controller.addAttachmentData(mail.attachment, mimeType: "text/plain", fileName: SupportMail.attachmentName)
        return controller
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let dismiss: () -> Void
        init(dismiss: @escaping () -> Void) { self.dismiss = dismiss }

        func mailComposeController(
            _ controller: MFMailComposeViewController,
            didFinishWith result: MFMailComposeResult,
            error: Error?
        ) {
            dismiss()
        }
    }
}
