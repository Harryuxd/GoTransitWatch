import SwiftUI
import UIKit

/// Marks the floating iPad navigation panel as the origin of every sheet,
/// including sheets presented by another sheet. Phone layouts have no anchor.
struct ShellIPadSheetAnchor: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.accessibilityIdentifier = ShellSheetPlacementView.anchorID
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

extension View {
    func shellSheet<Item: Identifiable, Sheet: View>(
        item: Binding<Item?>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Sheet
    ) -> some View {
        sheet(item: item, onDismiss: onDismiss) { item in
            content(item).background(ShellSheetPlacement())
        }
    }

    func shellSheet<Sheet: View>(
        isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Sheet
    ) -> some View {
        sheet(isPresented: isPresented, onDismiss: onDismiss) {
            content().background(ShellSheetPlacement())
        }
    }
}

private struct ShellSheetPlacement: UIViewRepresentable {
    func makeUIView(context: Context) -> ShellSheetPlacementView {
        ShellSheetPlacementView()
    }

    func updateUIView(_ uiView: ShellSheetPlacementView, context: Context) {
        uiView.setNeedsLayout()
    }
}

private final class ShellSheetPlacementView: UIView {
    static let anchorID = "shell.ipadSheetAnchor"

    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyPlacement()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyPlacement()
    }

    private func applyPlacement() {
        guard let window,
              let anchor = findAnchor(in: window),
              !anchor.isHidden, anchor.bounds.width > 0 else { return }
        var responder: UIResponder? = self
        while let current = responder {
            if let controller = current as? UIViewController,
               controller.presentingViewController != nil,
               let sheet = controller.presentationController as? UISheetPresentationController {
                // UIKit retains native detents, swipe dismissal, keyboard avoidance,
                // and SwiftUI's dismiss action while positioning over the left panel.
                if sheet.sourceView !== anchor {
                    sheet.sourceView = anchor
                }
                return
            }
            responder = current.next
        }
    }

    private func findAnchor(in view: UIView) -> UIView? {
        if view.accessibilityIdentifier == Self.anchorID { return view }
        for child in view.subviews {
            if let anchor = findAnchor(in: child) { return anchor }
        }
        return nil
    }
}
