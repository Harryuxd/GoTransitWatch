//
//  OfflineBannerOverlay.swift
//  Go Transit-Tracker
//
//  Floating red offline banner presented over all screens and sheets when disconnected.
//

import SwiftUI
import UIKit
import Combine

// MARK: - Banner Capsule View

struct OfflineBannerPillView: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 13, weight: .bold))
            Text("You’re currently offline")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background {
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.92, green: 0.18, blue: 0.18),
                            Color(red: 0.82, green: 0.12, blue: 0.12)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: Color.black.opacity(0.35), radius: 10, x: 0, y: 4)
        }
        .overlay {
            Capsule()
                .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("You’re currently offline")
    }
}

// MARK: - Overlay Host View

struct OfflineBannerOverlayHostView: View {
    @ObservedObject private var network = NetworkMonitor.shared

    var body: some View {
        VStack(spacing: 0) {
            if !network.isConnected {
                OfflineBannerPillView()
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer()
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.8), value: network.isConnected)
    }
}

// MARK: - Window Level Overlay Manager

private final class PassthroughHostingController<Content: View>: UIHostingController<Content> {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }
}

@MainActor
final class OfflineBannerWindowManager {
    static let shared = OfflineBannerWindowManager()

    private var overlayWindow: UIWindow?

    func configure(with windowScene: UIWindowScene) {
        if let existing = overlayWindow, existing.windowScene == windowScene {
            return
        }

        let window = UIWindow(windowScene: windowScene)
        window.windowLevel = UIWindow.Level.statusBar + 2
        window.backgroundColor = .clear
        window.isUserInteractionEnabled = false

        let host = PassthroughHostingController(rootView: OfflineBannerOverlayHostView())
        window.rootViewController = host
        window.isHidden = false

        self.overlayWindow = window
    }
}

// MARK: - SwiftUI View Modifier & Injector

struct OfflineBannerWindowInjector: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        DispatchQueue.main.async {
            if let windowScene = view.window?.windowScene {
                OfflineBannerWindowManager.shared.configure(with: windowScene)
            }
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        DispatchQueue.main.async {
            if let windowScene = uiView.window?.windowScene {
                OfflineBannerWindowManager.shared.configure(with: windowScene)
            }
        }
    }
}

extension View {
    /// Injects the floating offline banner window over all screens and sheets.
    func attachOfflineBanner() -> some View {
        background(OfflineBannerWindowInjector())
    }
}
