//
//  ShellSpotlightTour.swift
//  Go Transit-Tracker
//
//  One-time Routes coach marks: dims the screen, cuts a hole around each control,
//  and explains it in a native popover (date picker, platform chips, saving a trip).
//

import Combine
import SwiftUI
import UIKit

enum ShellSpotlightTour {
    static let seenKey = AppSettings.routesSpotlightSeenKey
    /// Riders who finished the tour before favourites shipped see this one step once.
    static let favoritesSeenKey = "tips.favoriteRouteSpotlightSeen.v1"
}

enum ShellSpotlightStep: Int, CaseIterable, Identifiable {
    case serviceDate
    case platformChip
    case saveTrip
    case favoriteRoute
    case busRoute, busSearch, busDate, busMenu

    var isBusStep: Bool { Self.busSteps.contains(self) }
    static let busSteps: Set<Self> = [.busRoute, .busSearch, .busDate, .busMenu]
    static let routeSteps: Set<Self> = [.serviceDate, .platformChip, .saveTrip, .favoriteRoute]

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .busRoute: return String(localized: "Choose a bus route", comment: "Buses tour: heading for route number circles.")
        case .busSearch: return String(localized: "Find a stop or route", comment: "Buses tour: heading for the search field.")
        case .busDate: return String(localized: "Choose your travel day", comment: "Buses tour: heading for the free date picker.")
        case .busMenu: return String(localized: "Nearby and saved buses", comment: "Buses tour: heading for the title menu.")
        case .serviceDate: return String(localized: "Change the day")
        case .platformChip: return String(localized: "Platform colours")
        case .saveTrip: return String(localized: "Add to My Trips")
        case .favoriteRoute: return String(localized: "Favourite routes")
        }
    }

    var message: String {
        switch self {
        case .busRoute:
            return String(localized: "Choose a number to see stops and the route on the map. Tap a stop to open trip details, or swipe it to see favourite options.", comment: "Buses tour: route circles, tapping a stop opens its next bus trip, and swipe actions.")
        case .busSearch:
            return String(localized: "Search by stop name or bus number. Pick a stop for departures, or a route to plan a trip in Search.", comment: "Buses tour: search results open a stop board or the Search tab.")
        case .busDate:
            return String(localized: "See bus schedules for another day. Full bus schedules and travel dates are free.", comment: "Buses tour: bus schedules and date selection do not require Pro.")
        case .busMenu:
            return String(localized: "Open this menu for nearby routes, favourite buses, and saved bus journeys.", comment: "Buses tour: title menu switches boards and opens saved routes.")
        case .serviceDate:
            return String(localized: "Tap the date to see trains for another day, up to two weeks ahead.")
        case .platformChip:
            return String(localized: "The colour shows how sure the platform is.")
        case .saveTrip:
            return String(localized: "Swipe left on a train to add it. Or tap the train, then tap Add to My Trips.")
        case .favoriteRoute:
            return String(localized: "Tap the star to save this route. Jump back to it from the All lines menu.")
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .serviceDate, .platformChip, .favoriteRoute: return 999
        case .saveTrip, .busRoute, .busSearch, .busDate, .busMenu: return 18
        }
    }

    var inset: CGFloat {
        switch self {
        case .serviceDate: return 18
        case .platformChip: return 12
        case .saveTrip, .busRoute, .busSearch, .busDate, .busMenu: return 0
        case .favoriteRoute: return 6
        }
    }

    /// Steps that must be on screen for the tour to be worth showing.
    static let required: Set<ShellSpotlightStep> = [.serviceDate, .saveTrip]
}

/// Views the tour points at. Frames are in window coordinates: targets live inside the
/// Routes sheet, while the tour draws in a full-screen cover over the whole window.
@MainActor
final class ShellSpotlightTargets: ObservableObject {
    static let shared = ShellSpotlightTargets()
    @Published private(set) var revision = 0
    private var anchors: [ShellSpotlightStep: WeakAnchor] = [:]

    private struct WeakAnchor {
        weak var view: UIView?
    }

    fileprivate func register(_ view: UIView, for step: ShellSpotlightStep) {
        anchors[step] = WeakAnchor(view: view)
        revision &+= 1
    }

    fileprivate func unregister(_ view: UIView, for step: ShellSpotlightStep) {
        guard anchors[step]?.view === view else { return }
        anchors[step] = nil
        revision &+= 1
    }

    fileprivate func layoutChanged() {
        revision &+= 1
    }

    func frame(for step: ShellSpotlightStep) -> CGRect? {
        guard let view = anchors[step]?.view, let window = view.window, !view.isHidden else { return nil }
        let frame = view.convert(view.bounds, to: window)
        return frame.width > 0 && frame.height > 0 ? frame : nil
    }

    /// Steps fully on screen, clear of the bottom edge.
    func visibleSteps() -> [ShellSpotlightStep] {
        ShellSpotlightStep.allCases.filter { step in
            guard let frame = frame(for: step), let window = anchors[step]?.view?.window else { return false }
            let bounds = window.bounds.inset(by: UIEdgeInsets(top: 0, left: 0, bottom: 24, right: 0))
            return bounds.contains(frame)
        }
    }

    var isReady: Bool {
        ShellSpotlightStep.required.isSubset(of: Set(visibleSteps()))
    }

    /// Ready for a tour limited to `steps` (all of them on screen).
    func isReady(only steps: Set<ShellSpotlightStep>) -> Bool {
        steps.isSubset(of: Set(visibleSteps()))
    }
}

extension EnvironmentValues {
    /// True on the one schedule row whose platform chip the tour points at.
    @Entry var shellSpotlightPlatformChip = false
}

extension View {
    /// Reports this view's position to the Routes tour until the rider has seen it.
    func shellSpotlightTarget(_ step: ShellSpotlightStep, isActive: Bool = true) -> some View {
        modifier(ShellSpotlightTargetModifier(step: step, isActive: isActive))
    }
}

private struct ShellSpotlightTargetModifier: ViewModifier {
    let step: ShellSpotlightStep
    let isActive: Bool
    @AppStorage(ShellSpotlightTour.seenKey) private var hasSeen = false
    @AppStorage(ShellSpotlightTour.favoritesSeenKey) private var hasSeenFavorites = false
    @AppStorage(UpdateReleaseFlow.busesTourKey) private var hasSeenBuses = false

    func body(content: Content) -> some View {
        let unseen = step.isBusStep ? !hasSeenBuses : (!hasSeen || (step == .favoriteRoute && !hasSeenFavorites))
        let tracks = isActive && unseen
        content
            .background {
                if tracks {
                    ShellSpotlightAnchor(step: step).allowsHitTesting(false)
                }
            }
            .onGeometryChange(for: CGRect.self) { proxy in
                tracks ? proxy.frame(in: .global) : .zero
            } action: { _ in
                if tracks { ShellSpotlightTargets.shared.layoutChanged() }
            }
    }
}

private struct ShellSpotlightAnchor: UIViewRepresentable {
    let step: ShellSpotlightStep

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.step = step
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {}

    final class AnchorView: UIView {
        var step: ShellSpotlightStep = .serviceDate

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                ShellSpotlightTargets.shared.unregister(self, for: step)
            } else {
                ShellSpotlightTargets.shared.register(self, for: step)
            }
        }
    }
}

private struct ShellSpotlightPopoverPresenter<Content: View>: UIViewControllerRepresentable {
    let step: ShellSpotlightStep?
    let sourceRect: CGRect
    let arrowEdge: Edge
    let onDismissed: () -> Void
    @ViewBuilder let content: (ShellSpotlightStep) -> Content

    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onDismissed = onDismissed
        controller.update(step: step, sourceRect: sourceRect, arrowEdge: arrowEdge) { AnyView(content($0)) }
    }

    final class Controller: UIViewController, UIPopoverPresentationControllerDelegate {
        var onDismissed: () -> Void = {}
        private var shownStep: ShellSpotlightStep?
        private var pendingStep: ShellSpotlightStep?
        private var sourceRect: CGRect = .zero
        private var arrowEdge: Edge = .top
        private var makeContent: (ShellSpotlightStep) -> AnyView = { _ in AnyView(EmptyView()) }
        private weak var hosting: UIHostingController<AnyView>?

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            presentPendingIfPossible()
        }

        func update(
            step: ShellSpotlightStep?,
            sourceRect: CGRect,
            arrowEdge: Edge,
            content: @escaping (ShellSpotlightStep) -> AnyView
        ) {
            self.sourceRect = sourceRect
            self.arrowEdge = arrowEdge
            makeContent = content
            if let step, step == shownStep, let hosting {
                let nextView = content(step)
                hosting.rootView = nextView
                let fitting = hosting.sizeThatFits(
                    in: CGSize(width: 320, height: UIView.layoutFittingExpandedSize.height)
                )
                hosting.preferredContentSize = CGSize(width: 320, height: ceil(fitting.height))
                let direction = arrowDirection(forContentHeight: ceil(fitting.height))
                if let popover = hosting.popoverPresentationController,
                   popover.permittedArrowDirections != direction {
                    popover.permittedArrowDirections = direction
                }
                return
            }
            pendingStep = step
            if shownStep != nil, let hosting {
                shownStep = nil
                hosting.presentingViewController?.dismiss(animated: true) { [weak self] in
                    self?.onDismissed()
                }
            } else {
                presentPendingIfPossible()
            }
        }

        private func presentPendingIfPossible() {
            guard let step = pendingStep, shownStep == nil, hosting == nil,
                  let window = view.window, presentedViewController == nil else { return }
            let rootView = makeContent(step)
            let hosting = UIHostingController(rootView: rootView)
            hosting.safeAreaRegions = []
            hosting.sizingOptions = .preferredContentSize
            hosting.overrideUserInterfaceStyle = .light
            hosting.view.backgroundColor = ShellSpotlightPopoverBackground.usesGlass ? .clear : .white
            hosting.view.layer.cornerRadius = ShellSpotlightPopoverBackground.cornerRadius
            hosting.view.layer.cornerCurve = .continuous
            hosting.view.clipsToBounds = true
            let fitting = hosting.sizeThatFits(
                in: CGSize(width: 320, height: UIView.layoutFittingExpandedSize.height)
            )
            hosting.preferredContentSize = CGSize(width: 320, height: ceil(fitting.height))
            hosting.modalPresentationStyle = .popover
            hosting.isModalInPresentation = true
            if let popover = hosting.popoverPresentationController {
                popover.popoverBackgroundViewClass = ShellSpotlightPopoverBackground.self
                popover.sourceView = window
                popover.sourceRect = sourceRect
                popover.permittedArrowDirections = arrowDirection(forContentHeight: ceil(fitting.height))
                popover.delegate = self
            }
            pendingStep = nil
            shownStep = step
            self.hosting = hosting
            present(hosting, animated: true)
        }

        /// UIKit squeezes a popover that doesn't fit on its arrow side, clipping the
        /// card, so flip to the side with room when the preferred one is too short.
        private func arrowDirection(forContentHeight height: CGFloat) -> UIPopoverArrowDirection {
            let preferred: UIPopoverArrowDirection = arrowEdge == .bottom ? .down : .up
            guard let window = view.window else { return preferred }
            let insets = window.safeAreaInsets
            let needed = height + 13 + 10
            let roomAbove = sourceRect.minY - insets.top
            let roomBelow = window.bounds.height - insets.bottom - sourceRect.maxY
            switch preferred {
            case .down where roomAbove < needed && roomBelow > roomAbove: return .up
            case .up where roomBelow < needed && roomAbove > roomBelow: return .down
            default: return preferred
            }
        }

        func adaptivePresentationStyle(
            for controller: UIPresentationController,
            traitCollection: UITraitCollection
        ) -> UIModalPresentationStyle {
            .none
        }

        func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
            false
        }
    }
}

private final class ShellSpotlightPopoverBackground: UIPopoverBackgroundView {
    static let cornerRadius: CGFloat = 24
    static var usesGlass: Bool {
        if #available(iOS 26, *) { return true }
        return false
    }

    private let shape = CAShapeLayer()
    private let arrow = CAShapeLayer()
    private let glassMask = UIView()
    private var glassView: UIVisualEffectView?
    private var storedArrowOffset: CGFloat = 0
    private var storedArrowDirection: UIPopoverArrowDirection = .up

    override var arrowOffset: CGFloat {
        get { storedArrowOffset }
        set { storedArrowOffset = newValue; setNeedsLayout() }
    }

    override var arrowDirection: UIPopoverArrowDirection {
        get { storedArrowDirection }
        set { storedArrowDirection = newValue; setNeedsLayout() }
    }

    override class func arrowBase() -> CGFloat { 28 }
    override class func arrowHeight() -> CGFloat { 13 }
    override class func contentViewInsets() -> UIEdgeInsets { .zero }
    override class var wantsDefaultContentAppearance: Bool { false }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.shadowColor = nil
        layer.shadowOpacity = 0
        shape.fillColor = UIColor.white.cgColor
        arrow.fillColor = UIColor.white.cgColor
        if #available(iOS 26, *) {
            let glass = UIGlassEffect()
            glass.tintColor = UIColor.white.withAlphaComponent(0.85)
            let glassView = UIVisualEffectView(effect: glass)
            glassView.overrideUserInterfaceStyle = .light
            glassView.mask = glassMask
            glassMask.layer.addSublayer(shape)
            glassMask.layer.addSublayer(arrow)
            addSubview(glassView)
            self.glassView = glassView
        } else {
            layer.addSublayer(shape)
            layer.addSublayer(arrow)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = Self.arrowHeight()
        let half = Self.arrowBase() / 2
        var body = bounds
        let path = UIBezierPath()
        switch arrowDirection {
        case .up:
            body = bounds.inset(by: UIEdgeInsets(top: height, left: 0, bottom: 0, right: 0))
            let x = bounds.midX + arrowOffset
            path.move(to: CGPoint(x: x - half, y: body.minY + 1))
            path.addQuadCurve(to: CGPoint(x: x, y: bounds.minY), controlPoint: CGPoint(x: x - half * 0.35, y: body.minY))
            path.addQuadCurve(to: CGPoint(x: x + half, y: body.minY + 1), controlPoint: CGPoint(x: x + half * 0.35, y: body.minY))
        case .down:
            body = bounds.inset(by: UIEdgeInsets(top: 0, left: 0, bottom: height, right: 0))
            let x = bounds.midX + arrowOffset
            path.move(to: CGPoint(x: x - half, y: body.maxY - 1))
            path.addQuadCurve(to: CGPoint(x: x, y: bounds.maxY), controlPoint: CGPoint(x: x - half * 0.35, y: body.maxY))
            path.addQuadCurve(to: CGPoint(x: x + half, y: body.maxY - 1), controlPoint: CGPoint(x: x + half * 0.35, y: body.maxY))
        case .left:
            body = bounds.inset(by: UIEdgeInsets(top: 0, left: height, bottom: 0, right: 0))
            let y = bounds.midY + arrowOffset
            path.move(to: CGPoint(x: body.minX + 1, y: y - half))
            path.addQuadCurve(to: CGPoint(x: bounds.minX, y: y), controlPoint: CGPoint(x: body.minX, y: y - half * 0.35))
            path.addQuadCurve(to: CGPoint(x: body.minX + 1, y: y + half), controlPoint: CGPoint(x: body.minX, y: y + half * 0.35))
        case .right:
            body = bounds.inset(by: UIEdgeInsets(top: 0, left: 0, bottom: 0, right: height))
            let y = bounds.midY + arrowOffset
            path.move(to: CGPoint(x: body.maxX - 1, y: y - half))
            path.addQuadCurve(to: CGPoint(x: bounds.maxX, y: y), controlPoint: CGPoint(x: body.maxX, y: y - half * 0.35))
            path.addQuadCurve(to: CGPoint(x: body.maxX - 1, y: y + half), controlPoint: CGPoint(x: body.maxX, y: y + half * 0.35))
        default:
            break
        }
        path.close()
        arrow.frame = bounds
        arrow.path = path.cgPath
        shape.frame = bounds
        shape.path = UIBezierPath(roundedRect: body, cornerRadius: Self.cornerRadius).cgPath
        glassView?.frame = bounds
        glassMask.frame = bounds
    }
}

// MARK: - Overlay

/// Presented in a clear full-screen cover so the dim covers every sheet underneath.
struct ShellSpotlightTourView: View {
    /// When set, only these steps are shown (e.g. the favourites step for riders
    /// who finished the tour before it existed).
    var onlySteps: Set<ShellSpotlightStep>? = nil
    /// `true` once the rider skips or finishes; `false` if the targets weren't on screen.
    let onFinish: (_ completed: Bool) -> Void

    @ObservedObject private var targets = ShellSpotlightTargets.shared
    @State private var steps: [ShellSpotlightStep] = []
    @State private var current: ShellSpotlightStep?
    @State private var presented: ShellSpotlightStep?
    @State private var containerSize: CGSize = .zero
    @State private var dimOpacity: Double = 0
    @State private var isFinishing = false

    private let animation: Animation = .interpolatingSpring(duration: 0.3, bounce: 0)

    var body: some View {
        Rectangle()
            .fill(Color.black.opacity(0.62))
            .mask {
                Rectangle()
                    .overlay(alignment: .topLeading) {
                        if let current, let frame = targets.frame(for: current) {
                            cutout(for: current, frame: frame)
                                .blendMode(.destinationOut)
                        }
                    }
            }
            .opacity(dimOpacity)
            .overlay(alignment: .topLeading) {
                popoverAnchor
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if current == nil, !steps.isEmpty { finish() }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { containerSize = $0 }
            .ignoresSafeArea()
            .task { await start() }
            .accessibilityAddTraits(.isModal)
    }

    private func cutout(for step: ShellSpotlightStep, frame: CGRect) -> some View {
        RoundedRectangle(cornerRadius: step.cornerRadius, style: .continuous)
            .frame(width: frame.width + step.inset, height: frame.height + step.inset)
            .offset(x: frame.minX - step.inset / 2, y: frame.minY - step.inset / 2)
    }

    private var popoverAnchor: some View {
        let step = current ?? steps.first ?? .serviceDate
        let frame = targets.frame(for: step) ?? .zero
        let edge: Edge = frame.midY > containerSize.height / 2 ? .bottom : .top
        return ShellSpotlightPopoverPresenter(
            step: presented,
            sourceRect: frame.insetBy(dx: -step.inset / 2, dy: -step.inset / 2),
            arrowEdge: edge,
            onDismissed: presentCurrentIfNeeded
        ) { step in
            card(for: step)
                .frame(width: 320)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.colorScheme, .light)
        }
        .frame(width: 0, height: 0)
        .allowsHitTesting(false)
    }

    private func card(for step: ShellSpotlightStep) -> some View {
        let index = steps.firstIndex(of: step) ?? 0
        let isLast = index == steps.count - 1
        return VStack(alignment: .leading, spacing: 14) {
        if steps.count > 1 {
            Text("\(index + 1) of \(steps.count)", comment: "Spotlight tour step counter, e.g. '1 of 3'")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ShellTheme.secondaryText)
        }

        VStack(alignment: .leading, spacing: 6) {
            Text(step.title)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Text(step.message)
                .font(.system(size: 15))
                .foregroundStyle(ShellTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }

            if step == .platformChip {
                platformLegend
            }

            HStack {
                Button {
                    finish()
                } label: {
                    Text("Skip")
                }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .opacity(isLast ? 0 : 1)
                    .disabled(isLast)
                Spacer(minLength: 0)
                Button {
                    if isLast {
                        finish()
                    } else {
                        advance(to: steps[index + 1])
                    }
                } label: {
                    Text(isLast ? String(localized: "Got it") : String(localized: "Next"))
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(Color("TransitGreen"))
            }
        }
        .padding(20)
    }

    private var platformLegend: some View {
        VStack(alignment: .leading, spacing: 10) {
            legendRow(
                platform: "5",
                text: String(localized: "Confirmed by GO. Head here.", comment: "Spotlight tour: platform legend for GO-confirmed platform")
            )
            legendRow(
                platform: "5 · Scheduled",
                text: String(localized: "From GO's timetable. It can still change.", comment: "Spotlight tour: platform legend for a platform in GO's timetable")
            )
            legendRow(
                platform: "5 · Likely",
                text: String(localized: "Our guess from past days. Check the screens.", comment: "Spotlight tour: platform legend for a platform the app guesses from past days")
            )
            legendRow(
                platform: nil,
                text: String(localized: "Not announced yet. Check closer to departure.", comment: "Spotlight tour: platform legend when platform not yet posted")
            )
        }
    }

    private func legendRow(platform: String?, text: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            ShellPlatformChip(platformText: platform, style: .filled, listRow: true)
                .frame(width: 104, alignment: .leading)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(ShellTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func start() async {
        try? await Task.sleep(for: .milliseconds(250))
        var visible = targets.visibleSteps().filter { (onlySteps ?? ShellSpotlightStep.routeSteps).contains($0) }
        if let onlySteps {
            visible = visible.filter { onlySteps.contains($0) }
            guard onlySteps.isSubset(of: Set(visible)) else {
                onFinish(false)
                return
            }
        } else if !ShellSpotlightStep.required.isSubset(of: Set(visible)) {
            onFinish(false)
            return
        }
        steps = visible
        var first = visible.first
        #if DEBUG
        let startIndex = UserDefaults.standard.integer(forKey: "ShellSpotlightStartStep") - 1
        if visible.indices.contains(startIndex) { first = visible[startIndex] }
        #endif
        withAnimation(animation) {
            dimOpacity = 1
            current = first
        }
        presented = first
    }

    private func advance(to step: ShellSpotlightStep) {
        presented = nil
        withAnimation(animation) { current = step }
    }

    private func presentCurrentIfNeeded() {
        guard !isFinishing, presented == nil, let current else { return }
        presented = current
    }

    private func finish() {
        guard !isFinishing else { return }
        isFinishing = true
        presented = nil
        withAnimation(animation) {
            current = nil
            dimOpacity = 0
        }
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            onFinish(true)
        }
    }
}
