//
//  ShellDeferredTabContent.swift
//  Go Transit-Tracker
//
//  `TabView` can build every tab’s root on launch; defer Union / Search / UP
//  until the rider selects that tab so their `.task` loaders and view models
//  do not compete with first paint. On first selection the tab paints its
//  placeholder in the same frame as the tap, then mounts the real root on the
//  next turn of the run loop, so the tab bar responds immediately.
//

import SwiftUI

enum ShellTabAppearAnimation {
    /// Already on screen, or a tab that should not move.
    case none
    /// First visit after launch: the real screen eases in over its placeholder.
    case ease

    var animation: Animation? {
        switch self {
        case .none: return nil
        case .ease: return ShellAddRouteModel.chainAnimation
        }
    }

    var transition: AnyTransition {
        switch self {
        case .none: return .identity
        case .ease: return .opacity
        }
    }
}

struct ShellDeferredTabContent<Tab: Hashable, Content: View, Placeholder: View>: View {
    @Environment(\.shellUsesWideLayout) private var usesWideLayout

    let tab: Tab
    @Binding var selection: Tab
    /// True when this tab was already opened during this launch, so a recreated
    /// tab shows its last screen instead of the placeholder.
    let startsMounted: Bool
    let appearance: ShellTabAppearAnimation
    let onMounted: () -> Void
    @ViewBuilder var content: () -> Content
    @ViewBuilder var placeholder: () -> Placeholder

    @State private var didMount: Bool
    @State private var mountTask: Task<Void, Never>?

    init(
        tab: Tab,
        selection: Binding<Tab>,
        startsMounted: Bool = false,
        appearance: ShellTabAppearAnimation = .none,
        onMounted: @escaping () -> Void = {},
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.tab = tab
        self._selection = selection
        self.startsMounted = startsMounted
        self.appearance = appearance
        self.onMounted = onMounted
        self.content = content
        self.placeholder = placeholder
        self._didMount = State(initialValue: startsMounted)
    }

    private var isSelected: Bool { selection == tab }

    var body: some View {
        Group {
            if didMount {
                content()
                    .transition(appearance.transition)
            } else {
                placeholder()
                    .transition(appearance.transition)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(ShellTheme.sheetBackground)
                    .allowsHitTesting(false)
            }
        }
        .animation(appearance.animation, value: didMount)
        // Match the immediate Routes tab: the deferred host must not restore
        // the system's top inset inside an already positioned phone panel.
        .ignoresSafeArea(.container, edges: usesWideLayout && UIDevice.current.userInterfaceIdiom == .phone ? .top : [])
        .onAppear {
            if isSelected { scheduleMount() }
        }
        .onChange(of: selection) { _, newValue in
            if newValue == tab { scheduleMount() }
        }
    }

    private func scheduleMount() {
        guard !didMount, mountTask == nil else { return }
        mountTask = Task { @MainActor in
            // One yield lets the placeholder commit before the root's
            // view models, catalogs and loaders are built.
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(16))
            didMount = true
            onMounted()
            mountTask = nil
        }
    }
}

extension ShellDeferredTabContent where Placeholder == Color {
    init(
        tab: Tab,
        selection: Binding<Tab>,
        startsMounted: Bool = false,
        appearance: ShellTabAppearAnimation = .none,
        onMounted: @escaping () -> Void = {},
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            tab: tab,
            selection: selection,
            startsMounted: startsMounted,
            appearance: appearance,
            onMounted: onMounted,
            content: content
        ) {
            ShellTheme.sheetBackground
        }
    }
}

/// First-frame stand-in for the Search tab: search field, mode chips and
/// suggestion rows, matching `ShellAddRouteFlow`'s entry step.
struct ShellSearchTabSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                ShellSkeleton.block(width: 120, height: 26, cornerRadius: 7)
                Spacer()
                ShellSkeleton.capsule(width: 36, height: 36)
            }
            ShellSkeleton.block(height: 46, cornerRadius: 14)
            HStack(spacing: 8) {
                ShellSkeleton.capsule(width: 72, height: 30)
                ShellSkeleton.capsule(width: 72, height: 30)
                ShellSkeleton.capsule(width: 64, height: 30)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<6, id: \.self) { index in
                    HStack(spacing: 12) {
                        ShellSkeleton.block(width: 24, height: 24, cornerRadius: 12)
                        VStack(alignment: .leading, spacing: 7) {
                            ShellSkeleton.block(width: index.isMultiple(of: 2) ? 164 : 138, height: 15)
                            ShellSkeleton.block(width: 106, height: 11, cornerRadius: 4)
                        }
                        Spacer(minLength: 8)
                    }
                    .padding(.vertical, 10)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.top, 18)
        .shimmering()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading search")
    }
}

/// First-frame stand-in for the UP Express tab: header and departure rows.
struct ShellBoardTabSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                ShellSkeleton.block(width: 140, height: 26, cornerRadius: 7)
                Spacer()
                ShellSkeleton.capsule(width: 36, height: 36)
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .shimmering()
            ForEach(0..<4, id: \.self) { _ in
                ShellScheduleSkeletonRow()
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading departures")
    }
}
