import SwiftUI
import UIKit

/// Marks the floating iPad navigation panel as the origin of every sheet,
/// including sheets presented by another sheet. Phone layouts have no anchor.
struct ShellIPadSheetAnchor: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        ShellSheetAnchorView()
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

private struct ShellPaywallHost: ViewModifier {
    @EnvironmentObject private var entitlementManager: EntitlementManager

    func body(content: Content) -> some View {
        content.shellCover(item: $entitlementManager.presentedPaywallSource,
                           onDismiss: ServiceAlertNotificationRouter.notifyPresenterReady) { source in
            ProPaywallView(source: source)
                .environmentObject(entitlementManager)
        }
    }
}

private struct ShellCover<Item: Identifiable, CoverContent: View>: ViewModifier {
    @Environment(\.shellUsesWideLayout) private var usesWideLayout
    let item: Binding<Item?>
    let onDismiss: (() -> Void)?
    let coverContent: (Item) -> CoverContent

    func body(content: Content) -> some View {
        if usesWideLayout {
            content.shellSheet(item: item, onDismiss: onDismiss) { item in
                coverContent(item)
                    .presentationDetents([.large])
            }
        } else {
            content.fullScreenCover(item: item, onDismiss: onDismiss, content: coverContent)
        }
    }
}

extension View {
    /// Attach inside a presented feature sheet, above its covered tab presenter.
    func shellPaywallHost() -> some View {
        modifier(ShellPaywallHost())
    }

    /// The Pro flow is a panel in the wide shell and retains its full-screen phone layout.
    func shellCover<Item: Identifiable, Content: View>(
        item: Binding<Item?>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        modifier(ShellCover(item: item, onDismiss: onDismiss, coverContent: content))
    }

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

/// A point at the panel's bottom center keeps short sheets bottom aligned too.
/// A full-height source rectangle centers short floating sheets vertically.
private final class ShellSheetAnchorView: UIView {
    let sourcePoint = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        sourcePoint.accessibilityIdentifier = ShellSheetPlacementView.anchorID
        addSubview(sourcePoint)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        sourcePoint.frame = CGRect(x: bounds.midX, y: max(0, bounds.maxY - 1), width: 1, height: 1)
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
    private let nestedAnchor = ShellSheetAnchorView()
    private var appliedPanelWidth: CGFloat?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(nestedAnchor)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyPlacement()
        // SwiftUI can attach the background before its presentation controller.
        DispatchQueue.main.async { [weak self] in self?.applyPlacement() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        nestedAnchor.frame = bounds
        nestedAnchor.layoutIfNeeded()
        applyPlacement()
    }

    private func applyPlacement() {
        // Only the wide shell places an anchor; the phone layout has none to find.
        guard let window, window.traitCollection.horizontalSizeClass == .regular else { return }
        var responder: UIResponder? = self
        while let current = responder {
            if let controller = current as? UIViewController,
               controller.presentingViewController != nil,
               let sheet = controller.presentationController as? UISheetPresentationController {
                // Nested sheets use an anchor inside their own presenter, as UIKit
                // requires, rather than reaching through to an unrelated root view.
                guard let presenter = controller.presentingViewController,
                      let anchor = findAnchor(in: presenter.view) ?? findAnchor(in: window),
                      !anchor.isHidden, anchor.bounds.width > 0 else { return }
                let panelWidth = anchor.superview?.bounds.width ?? 420
                // Apply each panel width once. SwiftUI's hosting controller can write its
                // own preferred size straight back; comparing against the live value then
                // re-sets it on every layout pass and hangs the app (open iPhone Duo pane).
                if abs((appliedPanelWidth ?? -1) - panelWidth) > 1 {
                    appliedPanelWidth = panelWidth
                    controller.preferredContentSize.width = panelWidth
                }
                sheet.prefersPageSizing = false
                sheet.widthFollowsPreferredContentSizeWhenEdgeAttached = true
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
