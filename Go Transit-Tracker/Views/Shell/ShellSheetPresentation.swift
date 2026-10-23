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

enum ShellSheetSide {
    /// Anchored to the side panel in the wide shell.
    case panel
    /// Its own sheet beside the panel, over the map.
    case secondary
}

private struct ShellSecondarySheetPlacement: ViewModifier {
    @Environment(\.shellUsesWideLayout) private var usesWideLayout
    let isActive: Bool

    func body(content: Content) -> some View {
        if #available(iOS 27.0, *), isActive, usesWideLayout {
            content.presentationPlacement(.trailing)
        } else {
            content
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

    /// `.secondary` sheets open as their own sheet on the map side of the wide shell
    /// (the trailing half of the iPhone Duo inner display) instead of over the panel.
    func shellSheet<Item: Identifiable, Sheet: View>(
        item: Binding<Item?>,
        side: ShellSheetSide = .panel,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Sheet
    ) -> some View {
        sheet(item: item, onDismiss: onDismiss) { item in
            content(item)
                .background(ShellSheetPlacement(anchorsToPanel: side == .panel))
                .modifier(ShellSecondarySheetPlacement(isActive: side == .secondary))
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
    var anchorsToPanel = true

    func makeUIView(context: Context) -> ShellSheetPlacementView {
        ShellSheetPlacementView()
    }

    func updateUIView(_ uiView: ShellSheetPlacementView, context: Context) {
        uiView.anchorsToPanel = anchorsToPanel
        uiView.setNeedsLayout()
    }
}

private final class ShellSheetPlacementView: UIView {
    static let anchorID = "shell.ipadSheetAnchor"
    /// False for secondary sheets: UIKit ignores `preferredPlacement` once a
    /// `sourceView` is set. They still host an anchor for sheets they present.
    var anchorsToPanel = true
    private let nestedAnchor = ShellSheetAnchorView()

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
                guard anchorsToPanel else {
                    sizeBesidePanel(controller, sheet: sheet, in: window)
                    return
                }
                // Nested sheets use an anchor inside their own presenter, as UIKit
                // requires, rather than reaching through to an unrelated root view.
                guard let presenter = controller.presentingViewController,
                      let anchor = findAnchor(in: presenter.view) ?? findAnchor(in: window),
                      !anchor.isHidden, anchor.bounds.width > 0 else { return }
                let panelWidth = anchor.superview?.bounds.width ?? 420
                if abs(controller.preferredContentSize.width - panelWidth) > 1 {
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

    /// A secondary sheet takes the map side: as wide as the space trailing the
    /// panel (the root shell's anchor marks the panel's frame), capped for reading.
    private func sizeBesidePanel(_ controller: UIViewController, sheet: UISheetPresentationController, in window: UIWindow) {
        guard let rootView = window.rootViewController?.view,
              let panel = findAnchor(in: rootView)?.superview else { return }
        let panelMaxX = panel.convert(panel.bounds, to: window).maxX
        // A gap after the panel plus the sheet's own inset from the trailing edge.
        // The sheet sits below the status column, so that inset doesn't apply.
        let available = window.bounds.width - panelMaxX - 16 - 8
        let width = min(max(available, 320), 560)
        if abs(controller.preferredContentSize.width - width) > 1 {
            controller.preferredContentSize.width = width
        }
        sheet.prefersPageSizing = false
        sheet.widthFollowsPreferredContentSizeWhenEdgeAttached = true
    }

    private func findAnchor(in view: UIView) -> UIView? {
        if view.accessibilityIdentifier == Self.anchorID { return view }
        for child in view.subviews {
            if let anchor = findAnchor(in: child) { return anchor }
        }
        return nil
    }
}
