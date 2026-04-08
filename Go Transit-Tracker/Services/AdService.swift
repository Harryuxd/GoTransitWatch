import SwiftUI
import Combine

enum AdPlacement: String {
    case map
    case union
}

enum AdDisplayStyle: Hashable {
    case adaptive(AdPlacement)
    case banner
    case largeBanner
    case mediumRectangle
    case native

    var previewHeight: CGFloat {
        switch self {
        case .adaptive:
            return 50
        case .banner:
            return 50
        case .largeBanner:
            return 100
        case .mediumRectangle:
            return 250
        case .native:
            return 360
        }
    }
}

enum AdMobConfig {
    static let appID = "ca-app-pub-3940256099942544~1458002511"
    static let nativeTestUnitID = "ca-app-pub-3940256099942544/3986624511"

    static func bannerUnitID(for placement: AdPlacement) -> String {
        #if DEBUG
        return "ca-app-pub-3940256099942544/2435281174"
        #else
        switch placement {
        case .map:
            return "ca-app-pub-3940256099942544/2435281174"
        case .union:
            return "ca-app-pub-3940256099942544/2435281174"
        }
        #endif
    }

    static var nativeUnitID: String {
        #if DEBUG
        return nativeTestUnitID
        #else
        return nativeTestUnitID
        #endif
    }
}

#if os(iOS) && canImport(GoogleMobileAds)
import GoogleMobileAds
import OSLog
import UIKit

@MainActor
final class AdService {
    static let shared = AdService()

    private var started = false

    func startIfNeeded() {
        guard !started else { return }
        started = true
        MobileAds.shared.start(completionHandler: nil)
    }

    // Request non-personalized ads only for this release so the app can ship
    // without an ATT prompt or a cross-app tracking dependency.
    func configuredRequest() -> Request {
        let request = Request()
        let extras = Extras()
        extras.additionalParameters = ["npa": "1"]
        request.register(extras)
        return request
    }
}

enum NativeAdLoadState: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}

@MainActor
final class NativeAdViewModel: NSObject, ObservableObject {
    @Published private(set) var nativeAd: NativeAd?
    @Published private(set) var state: NativeAdLoadState = .idle
    @Published private(set) var impressionCount = 0
    @Published private(set) var clickCount = 0

    private let logger = Logger(subsystem: "com.harryuxd.gotransittracker", category: "NativeAds")
    private var adLoader: AdLoader?
    private var isLoading = false

    func refreshAd() {
        guard !isLoading else { return }

        AdService.shared.startIfNeeded()
        state = .loading
        nativeAd = nil
        isLoading = true

        let nativeOptions = NativeAdViewAdOptions()
        nativeOptions.preferredAdChoicesPosition = .topRightCorner

        let loader = AdLoader(
            adUnitID: AdMobConfig.nativeUnitID,
            rootViewController: nil,
            adTypes: [.native],
            options: [nativeOptions]
        )
        adLoader = loader
        loader.delegate = self
        loader.load(AdService.shared.configuredRequest())
    }
}

struct AdBannerPlacementView: View {
    @EnvironmentObject private var entitlementManager: EntitlementManager
    let placement: AdPlacement

    var body: some View {
        Group {
            if entitlementManager.isProActive {
                EmptyView()
            } else {
                AdMobDisplayView(style: .adaptive(placement))
                    .frame(height: AdDisplayStyle.adaptive(placement).previewHeight)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct NativeAdPreviewCard: View {
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @ObservedObject var viewModel: NativeAdViewModel
    private let previewHeight: CGFloat = 360

    var body: some View {
        Group {
            if entitlementManager.isProActive {
                nativeStateCard(
                    title: "Ads are hidden for Pro",
                    detail: "Native ad previews are unavailable while the Pro entitlement is active."
                )
            } else {
                ZStack {
                    switch viewModel.state {
                    case .idle, .loading:
                        nativeLoadingCard
                    case .loaded:
                        if let nativeAd = viewModel.nativeAd {
                            NativeAdCardView(nativeAd: nativeAd)
                                .frame(maxWidth: .infinity)
                                .frame(height: previewHeight)
                                .transition(.opacity)
                        } else {
                            nativeStateCard(
                                title: "Preparing native ad",
                                detail: "The loader finished without a usable ad payload."
                            )
                        }
                    case .failed(let message):
                        nativeStateCard(
                            title: "Native ad unavailable",
                            detail: message
                        )
                    }
                }
                .animation(.easeOut(duration: 0.22), value: viewModel.state)
                .task {
                    if case .idle = viewModel.state {
                        viewModel.refreshAd()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: previewHeight)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var nativeLoadingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Ad")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Color("GOGreen"))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color("GOGreen").opacity(0.12), in: Capsule())
                Spacer()
            }

            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(UIColor.secondarySystemBackground))
                .frame(height: 180)
                .overlay {
                    ProgressView()
                        .tint(Color("GOGreen"))
                }

            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(UIColor.secondarySystemBackground))
                    .frame(height: 18)
                    .frame(maxWidth: 220, alignment: .leading)
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(UIColor.secondarySystemBackground))
                    .frame(height: 14)
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(UIColor.secondarySystemBackground))
                    .frame(height: 14)
                    .frame(maxWidth: 210, alignment: .leading)
            }

            Spacer(minLength: 0)
        }
        .padding(18)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func nativeStateCard(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Ad")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Color("GOGreen"))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color("GOGreen").opacity(0.12), in: Capsule())
                Spacer()
            }

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.system(size: 22, weight: .black, design: .rounded))
                    .foregroundStyle(Color.black)
                Text(detail)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(18)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct CompactNativeAdPreviewCard: View {
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @ObservedObject var viewModel: NativeAdViewModel
    private let compactPreviewHeight: CGFloat = 118

    var body: some View {
        Group {
            if entitlementManager.isProActive {
                compactStateCard(
                    title: "Ads hidden for Pro",
                    detail: "Compact native previews are unavailable while Pro is active."
                )
            } else {
                ZStack {
                    switch viewModel.state {
                    case .idle, .loading:
        compactLoadingCard
                    case .loaded:
                        if let nativeAd = viewModel.nativeAd {
                            CompactNativeAdCardView(nativeAd: nativeAd)
                                .frame(maxWidth: .infinity)
                                .frame(height: compactPreviewHeight)
                                .transition(.opacity)
                        } else {
                            compactStateCard(
                                title: "Preparing compact ad",
                                detail: "The loader finished without a usable ad payload."
                            )
                        }
                    case .failed(let message):
                        compactStateCard(
                            title: "Compact native ad unavailable",
                            detail: message
                        )
                    }
                }
                .animation(.easeOut(duration: 0.22), value: viewModel.state)
                .task {
                    if case .idle = viewModel.state {
                        viewModel.refreshAd()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: compactPreviewHeight)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var compactLoadingCard: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(UIColor.secondarySystemBackground))
                .frame(width: 60, height: 60)
                .overlay {
                    ProgressView()
                        .tint(Color("GOGreen"))
                }

            VStack(alignment: .leading, spacing: 5) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(UIColor.secondarySystemBackground))
                    .frame(width: 70, height: 12)
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(UIColor.secondarySystemBackground))
                    .frame(height: 16)
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(UIColor.secondarySystemBackground))
                    .frame(height: 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func compactStateCard(title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(UIColor.secondarySystemBackground))
                .frame(width: 60, height: 60)
                .overlay {
                    Image(systemName: "megaphone")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color("GOGreen"))
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct SmallTemplateNativeAdPreviewCard: View {
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @ObservedObject var viewModel: NativeAdViewModel
    private let previewHeight: CGFloat = 120

    var body: some View {
        Group {
            if entitlementManager.isProActive {
                compactStateCard(
                    title: "Ads hidden for Pro",
                    detail: "Small-template native previews are unavailable while Pro is active."
                )
            } else {
                ZStack {
                    switch viewModel.state {
                    case .idle, .loading:
                        compactLoadingCard
                    case .loaded:
                        if let nativeAd = viewModel.nativeAd {
                            SmallTemplateNativeAdCardView(nativeAd: nativeAd)
                                .frame(maxWidth: .infinity)
                                .frame(height: previewHeight)
                                .transition(.opacity)
                        } else {
                            compactStateCard(
                                title: "Preparing small template",
                                detail: "The loader finished without a usable ad payload."
                            )
                        }
                    case .failed(let message):
                        compactStateCard(
                            title: "Small template unavailable",
                            detail: message
                        )
                    }
                }
                .animation(.easeOut(duration: 0.22), value: viewModel.state)
                .task {
                    if case .idle = viewModel.state {
                        viewModel.refreshAd()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: previewHeight)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var compactLoadingCard: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(UIColor.secondarySystemBackground))
                .frame(width: 60, height: 60)
                .overlay {
                    ProgressView()
                        .tint(Color("GOGreen"))
                }

            VStack(alignment: .leading, spacing: 5) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(UIColor.secondarySystemBackground))
                    .frame(width: 80, height: 12)
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(UIColor.secondarySystemBackground))
                    .frame(height: 15)
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(UIColor.secondarySystemBackground))
                    .frame(height: 12)
                    .frame(maxWidth: 180, alignment: .leading)
            }

            Spacer(minLength: 0)

            RoundedRectangle(cornerRadius: 999, style: .continuous)
                .fill(Color(UIColor.secondarySystemBackground))
                .frame(width: 64, height: 30)
        }
        .padding(12)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func compactStateCard(title: String, detail: String) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(UIColor.secondarySystemBackground))
                .frame(width: 60, height: 60)
                .overlay {
                    Image(systemName: "megaphone")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color("GOGreen"))
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct AdMobDisplayView: UIViewRepresentable {
    let style: AdDisplayStyle

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> BannerContainerView {
        AdService.shared.startIfNeeded()
        let view = BannerContainerView()
        view.configure(style: style, coordinator: context.coordinator)
        return view
    }

    func updateUIView(_ uiView: BannerContainerView, context: Context) {
        uiView.configure(style: style, coordinator: context.coordinator)
    }

    final class Coordinator: NSObject, BannerViewDelegate {
        fileprivate var isLoaded = false

        func bannerViewDidReceiveAd(_ bannerView: BannerView) {
            isLoaded = true
            (bannerView.superview as? BannerContainerView)?.updateVisibility(isVisible: true)
        }

        func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
            isLoaded = false
            (bannerView.superview as? BannerContainerView)?.updateVisibility(isVisible: false)
        }
    }
}

final class BannerContainerView: UIView {
    private let bannerView = BannerView()
    private let fallbackLabel = UILabel()
    private var style: AdDisplayStyle?
    private let heightConstraint: NSLayoutConstraint
    private var hasLoadedRequest = false
    private var lastWidth: CGFloat = 0
    private weak var bannerDelegate: BannerViewDelegate?

    override init(frame: CGRect) {
        heightConstraint = bannerView.heightAnchor.constraint(equalToConstant: AdDisplayStyle.banner.previewHeight)
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear

        bannerView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bannerView)

        fallbackLabel.translatesAutoresizingMaskIntoConstraints = false
        fallbackLabel.textAlignment = .center
        fallbackLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        fallbackLabel.textColor = UIColor.secondaryLabel
        fallbackLabel.backgroundColor = UIColor.secondarySystemBackground
        fallbackLabel.layer.cornerRadius = 10
        fallbackLabel.layer.masksToBounds = true
        fallbackLabel.isHidden = true
        addSubview(fallbackLabel)

        NSLayoutConstraint.activate([
            bannerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            bannerView.trailingAnchor.constraint(equalTo: trailingAnchor),
            bannerView.topAnchor.constraint(equalTo: topAnchor),
            bannerView.bottomAnchor.constraint(equalTo: bottomAnchor),
            fallbackLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            fallbackLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            fallbackLabel.topAnchor.constraint(equalTo: topAnchor),
            fallbackLabel.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: AdDisplayStyle.banner.previewHeight),
            heightConstraint
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    fileprivate func configure(style: AdDisplayStyle, coordinator: AdMobDisplayView.Coordinator) {
        self.style = style
        self.bannerDelegate = coordinator

        bannerView.adUnitID = adUnitID(for: style)
        bannerView.rootViewController = nearestViewController()
        bannerView.delegate = bannerDelegate

        let containerWidth = bounds.width > 0 ? bounds.width : (superview?.bounds.width ?? 0)
        let roundedWidth = floor(max(containerWidth - 24, 1))
        let adSize = size(for: style, width: roundedWidth)
        let needsResize = abs(lastWidth - roundedWidth) > 1
        if needsResize || bannerView.adSize.size.width != adSize.size.width || bannerView.adSize.size.height != adSize.size.height {
            bannerView.adSize = adSize
            heightConstraint.constant = adSize.size.height
            lastWidth = roundedWidth
            hasLoadedRequest = false
        }

        let requiresResolvedWidth: Bool = {
            if case .adaptive = style { return true }
            return false
        }()

        guard (!requiresResolvedWidth || roundedWidth > 1), bannerView.rootViewController != nil else { return }
        guard !hasLoadedRequest else { return }

        heightConstraint.constant = adSize.size.height
        fallbackLabel.text = debugFallbackText(for: style)
        fallbackLabel.isHidden = true
        bannerView.isHidden = false
        hasLoadedRequest = true
        bannerView.load(AdService.shared.configuredRequest())
    }

    func updateVisibility(isVisible: Bool) {
        bannerView.isHidden = !isVisible
        #if DEBUG
        fallbackLabel.isHidden = isVisible
        #endif
        alpha = 1
        isUserInteractionEnabled = isVisible
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        if let style, let coordinator = bannerDelegate as? AdMobDisplayView.Coordinator {
            configure(style: style, coordinator: coordinator)
        }
    }

    private func nearestViewController() -> UIViewController? {
        sequence(first: next, next: { $0?.next }).first { $0 is UIViewController } as? UIViewController
    }

    private func debugFallbackText(for style: AdDisplayStyle) -> String {
        switch style {
        case .adaptive(let placement):
            switch placement {
            case .map:
                return "Map adaptive banner"
            case .union:
                return "Union adaptive banner"
            }
        case .banner:
            return "Standard banner 320x50"
        case .largeBanner:
            return "Large banner 320x100"
        case .mediumRectangle:
            return "Medium rectangle 300x250"
        case .native:
            return "Native ad preview"
        }
    }

    private func adUnitID(for style: AdDisplayStyle) -> String {
        switch style {
        case .adaptive(let placement):
            return AdMobConfig.bannerUnitID(for: placement)
        case .banner, .largeBanner, .mediumRectangle, .native:
            return AdMobConfig.bannerUnitID(for: .map)
        }
    }

    private func size(for style: AdDisplayStyle, width: CGFloat) -> AdSize {
        switch style {
        case .adaptive:
            return GoogleMobileAds.currentOrientationAnchoredAdaptiveBanner(width: width)
        case .banner:
            return AdSizeBanner
        case .largeBanner:
            return AdSizeLargeBanner
        case .mediumRectangle:
            return AdSizeMediumRectangle
        case .native:
            return AdSizeMediumRectangle
        }
    }
}

final class NativeAdUIKitView: NativeAdView {
    private let adBadge = UILabel()
    private let adChoicesSpacer = UIView()
    private let mediaAssetView = MediaView()
    private let headlineLabel = UILabel()
    private let bodyLabel = UILabel()
    private let iconViewContainer = UIImageView()
    private let callToActionLabel = UILabel()
    private let topRow = UIView()
    private let copyStack = UIStackView()
    private let contentStack = UIStackView()
    private let topRowHeight: CGFloat = 28
    private var mediaHeightConstraint: NSLayoutConstraint?

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .white
        layer.cornerRadius = 24
        layer.cornerCurve = .continuous
        clipsToBounds = true

        setupViews()
        setupHierarchy()
        setupConstraints()
        registerAssetViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(nativeAd: NativeAd) {
        headlineLabel.text = nativeAd.headline
        bodyLabel.text = nativeAd.body ?? nativeAd.advertiser
        bodyLabel.isHidden = (nativeAd.body ?? nativeAd.advertiser) == nil

        if let image = nativeAd.icon?.image {
            iconViewContainer.image = image
            iconViewContainer.isHidden = false
        } else {
            iconViewContainer.image = nil
            iconViewContainer.isHidden = true
        }

        if let callToAction = nativeAd.callToAction, !callToAction.isEmpty {
            callToActionLabel.text = callToAction
            callToActionLabel.isHidden = false
        } else {
            callToActionLabel.text = nil
            callToActionLabel.isHidden = true
        }

        mediaAssetView.mediaContent = nativeAd.mediaContent
        mediaAssetView.contentMode = nativeAd.mediaContent.hasVideoContent ? .scaleAspectFill : .scaleAspectFit

        let aspectRatio = nativeAd.mediaContent.aspectRatio
        mediaHeightConstraint?.isActive = false
        if aspectRatio > 0 {
            let height = max(140, min(190, 300 / CGFloat(aspectRatio)))
            mediaHeightConstraint = mediaAssetView.heightAnchor.constraint(equalToConstant: height)
        } else {
            mediaHeightConstraint = mediaAssetView.heightAnchor.constraint(equalToConstant: 160)
        }
        mediaHeightConstraint?.isActive = true

        callToActionView?.isUserInteractionEnabled = false
        self.nativeAd = nativeAd
    }

    private func setupViews() {
        adBadge.text = "Ad"
        adBadge.font = .systemFont(ofSize: 11, weight: .bold)
        adBadge.textColor = UIColor(named: "GOGreen")
        adBadge.textAlignment = .center
        adBadge.layer.borderColor = adBadge.textColor.cgColor
        adBadge.layer.borderWidth = 1
        adBadge.layer.cornerRadius = 3
        adBadge.layer.masksToBounds = true
        adBadge.translatesAutoresizingMaskIntoConstraints = false

        adChoicesSpacer.translatesAutoresizingMaskIntoConstraints = false
        adChoicesSpacer.isUserInteractionEnabled = false
        adChoicesSpacer.backgroundColor = .clear

        topRow.translatesAutoresizingMaskIntoConstraints = false
        topRow.clipsToBounds = true

        mediaAssetView.translatesAutoresizingMaskIntoConstraints = false
        mediaAssetView.clipsToBounds = true
        mediaAssetView.layer.cornerRadius = 18
        mediaAssetView.layer.cornerCurve = .continuous
        mediaAssetView.backgroundColor = .secondarySystemBackground

        headlineLabel.font = .systemFont(ofSize: 22, weight: .heavy)
        headlineLabel.textColor = .label
        headlineLabel.numberOfLines = 2

        bodyLabel.font = .systemFont(ofSize: 14, weight: .medium)
        bodyLabel.textColor = .secondaryLabel
        bodyLabel.numberOfLines = 3

        iconViewContainer.translatesAutoresizingMaskIntoConstraints = false
        iconViewContainer.contentMode = .scaleAspectFill
        iconViewContainer.clipsToBounds = true
        iconViewContainer.layer.cornerRadius = 12
        iconViewContainer.layer.cornerCurve = .continuous
        iconViewContainer.backgroundColor = .secondarySystemBackground

        callToActionLabel.font = .systemFont(ofSize: 15, weight: .bold)
        callToActionLabel.textColor = .white
        callToActionLabel.textAlignment = .center
        callToActionLabel.backgroundColor = UIColor(named: "GOGreen")
        callToActionLabel.layer.cornerRadius = 14
        callToActionLabel.layer.cornerCurve = .continuous
        callToActionLabel.layer.masksToBounds = true
        callToActionLabel.numberOfLines = 2

        copyStack.axis = .vertical
        copyStack.spacing = 8

        contentStack.axis = .vertical
        contentStack.spacing = 16
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        layer.borderColor = UIColor.systemGray5.cgColor
        layer.borderWidth = 1
    }

    private func setupHierarchy() {
        addSubview(contentStack)

        topRow.addSubview(adBadge)
        topRow.addSubview(adChoicesSpacer)
        copyStack.addArrangedSubview(headlineLabel)
        copyStack.addArrangedSubview(bodyLabel)
        copyStack.addArrangedSubview(iconViewContainer)
        copyStack.addArrangedSubview(callToActionLabel)

        contentStack.addArrangedSubview(topRow)
        contentStack.addArrangedSubview(mediaAssetView)
        contentStack.addArrangedSubview(copyStack)
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            contentStack.topAnchor.constraint(equalTo: topAnchor, constant: 18),
            contentStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -18),

            adBadge.leadingAnchor.constraint(equalTo: topRow.leadingAnchor),
            adBadge.topAnchor.constraint(equalTo: topRow.topAnchor),
            adBadge.bottomAnchor.constraint(lessThanOrEqualTo: topRow.bottomAnchor),
            adBadge.widthAnchor.constraint(equalToConstant: 28),
            adBadge.heightAnchor.constraint(equalToConstant: 20),

            adChoicesSpacer.trailingAnchor.constraint(equalTo: topRow.trailingAnchor),
            adChoicesSpacer.topAnchor.constraint(equalTo: topRow.topAnchor),
            adChoicesSpacer.widthAnchor.constraint(equalToConstant: 28),
            adChoicesSpacer.heightAnchor.constraint(equalToConstant: 28),

            topRow.heightAnchor.constraint(equalToConstant: topRowHeight),

            iconViewContainer.widthAnchor.constraint(equalToConstant: 40),
            iconViewContainer.heightAnchor.constraint(equalToConstant: 40),

            callToActionLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 48)
        ])
    }

    private func registerAssetViews() {
        headlineView = headlineLabel
        bodyView = bodyLabel
        iconView = iconViewContainer
        callToActionView = callToActionLabel
        mediaView = mediaAssetView
    }
}

struct NativeAdCardView: UIViewRepresentable {
    let nativeAd: NativeAd

    func makeUIView(context: Context) -> NativeAdUIKitView {
        let view = NativeAdUIKitView()
        view.apply(nativeAd: nativeAd)
        return view
    }

    func updateUIView(_ uiView: NativeAdUIKitView, context: Context) {
        uiView.apply(nativeAd: nativeAd)
    }
}

final class CompactNativeAdUIKitView: NativeAdView {
    private let adBadge = UILabel()
    private let iconViewContainer = UIImageView()
    private let headlineLabel = UILabel()
    private let bodyLabel = UILabel()
    private let callToActionLabel = UILabel()
    private let callToActionContainer = UIView()
    private let adChoicesSpacer = UIView()
    private let topRow = UIView()
    private let textStack = UIStackView()
    private let contentStack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .white
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous
        clipsToBounds = true

        setupViews()
        setupHierarchy()
        setupConstraints()
        registerAssetViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(nativeAd: NativeAd) {
        headlineLabel.text = nativeAd.headline
        bodyLabel.text = nativeAd.body ?? "Compact native test ad"
        bodyLabel.isHidden = false

        if let image = nativeAd.icon?.image {
            iconViewContainer.image = image
            iconViewContainer.isHidden = false
        } else {
            iconViewContainer.image = UIImage(named: "AppGOtrain3dLarge") ?? UIImage(named: "GOtrain3dLarge")
            iconViewContainer.isHidden = false
        }

        if let cta = nativeAd.callToAction, !cta.isEmpty {
            callToActionLabel.text = cta
            callToActionLabel.isHidden = false
        } else {
            callToActionLabel.text = nil
            callToActionLabel.isHidden = true
        }

        callToActionView?.isUserInteractionEnabled = false
        self.nativeAd = nativeAd
    }

    private func setupViews() {
        adBadge.text = "Ad"
        adBadge.font = .systemFont(ofSize: 11, weight: .bold)
        adBadge.textColor = UIColor(named: "GOGreen")
        adBadge.textAlignment = .center
        adBadge.layer.borderColor = adBadge.textColor.cgColor
        adBadge.layer.borderWidth = 1
        adBadge.layer.cornerRadius = 3
        adBadge.layer.masksToBounds = true
        adBadge.translatesAutoresizingMaskIntoConstraints = false

        adChoicesSpacer.translatesAutoresizingMaskIntoConstraints = false
        adChoicesSpacer.isUserInteractionEnabled = false
        adChoicesSpacer.backgroundColor = .clear

        topRow.translatesAutoresizingMaskIntoConstraints = false
        topRow.clipsToBounds = true

        iconViewContainer.translatesAutoresizingMaskIntoConstraints = false
        iconViewContainer.contentMode = .scaleAspectFit
        iconViewContainer.clipsToBounds = true
        iconViewContainer.layer.cornerRadius = 14
        iconViewContainer.layer.cornerCurve = .continuous
        iconViewContainer.backgroundColor = .secondarySystemBackground

        headlineLabel.font = .systemFont(ofSize: 14, weight: .bold)
        headlineLabel.textColor = .label
        headlineLabel.numberOfLines = 2
        headlineLabel.lineBreakMode = .byWordWrapping
        headlineLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        headlineLabel.setContentCompressionResistancePriority(.required, for: .vertical)

        bodyLabel.font = .systemFont(ofSize: 11, weight: .medium)
        bodyLabel.textColor = .secondaryLabel
        bodyLabel.numberOfLines = 2
        bodyLabel.lineBreakMode = .byWordWrapping
        bodyLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        bodyLabel.setContentCompressionResistancePriority(.required, for: .vertical)

        callToActionLabel.font = .systemFont(ofSize: 11, weight: .bold)
        callToActionLabel.textColor = .white
        callToActionLabel.textAlignment = .center
        callToActionLabel.backgroundColor = UIColor(named: "GOGreen")
        callToActionLabel.layer.cornerRadius = 10
        callToActionLabel.layer.cornerCurve = .continuous
        callToActionLabel.layer.masksToBounds = true
        callToActionLabel.numberOfLines = 1
        callToActionLabel.translatesAutoresizingMaskIntoConstraints = false
        callToActionLabel.setContentHuggingPriority(.required, for: .horizontal)
        callToActionLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        callToActionContainer.translatesAutoresizingMaskIntoConstraints = false
        callToActionContainer.setContentHuggingPriority(.required, for: .horizontal)
        callToActionContainer.setContentCompressionResistancePriority(.required, for: .horizontal)

        textStack.axis = .vertical
        textStack.spacing = 3
        textStack.alignment = .fill
        textStack.distribution = .fill
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textStack.setContentHuggingPriority(.defaultLow, for: .horizontal)
    }

    private func setupHierarchy() {
        addSubview(contentStack)
        topRow.addSubview(adBadge)
        topRow.addSubview(adChoicesSpacer)
        callToActionContainer.addSubview(callToActionLabel)

        textStack.addArrangedSubview(topRow)
        textStack.addArrangedSubview(headlineLabel)
        textStack.addArrangedSubview(bodyLabel)
        textStack.addArrangedSubview(callToActionContainer)

        contentStack.axis = .horizontal
        contentStack.alignment = .center
        contentStack.spacing = 10
        contentStack.distribution = .fill
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(iconViewContainer)
        contentStack.addArrangedSubview(textStack)
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            contentStack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            contentStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),

            iconViewContainer.widthAnchor.constraint(equalToConstant: 60),
            iconViewContainer.heightAnchor.constraint(equalToConstant: 60),

            textStack.widthAnchor.constraint(greaterThanOrEqualToConstant: 180),

            adBadge.leadingAnchor.constraint(equalTo: topRow.leadingAnchor),
            adBadge.topAnchor.constraint(equalTo: topRow.topAnchor),
            adBadge.widthAnchor.constraint(equalToConstant: 28),
            adBadge.heightAnchor.constraint(equalToConstant: 20),

            adChoicesSpacer.trailingAnchor.constraint(equalTo: topRow.trailingAnchor),
            adChoicesSpacer.topAnchor.constraint(equalTo: topRow.topAnchor),
            adChoicesSpacer.widthAnchor.constraint(equalToConstant: 20),
            adChoicesSpacer.heightAnchor.constraint(equalToConstant: 20),

            topRow.heightAnchor.constraint(equalToConstant: 20),

            callToActionLabel.leadingAnchor.constraint(equalTo: callToActionContainer.leadingAnchor, constant: 10),
            callToActionLabel.trailingAnchor.constraint(equalTo: callToActionContainer.trailingAnchor, constant: -10),
            callToActionLabel.topAnchor.constraint(equalTo: callToActionContainer.topAnchor),
            callToActionLabel.bottomAnchor.constraint(equalTo: callToActionContainer.bottomAnchor),
            callToActionLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 52),
            callToActionLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 28)
        ])
    }

    private func registerAssetViews() {
        headlineView = headlineLabel
        bodyView = bodyLabel
        iconView = iconViewContainer
        callToActionView = callToActionLabel
    }
}

struct CompactNativeAdCardView: UIViewRepresentable {
    let nativeAd: NativeAd

    func makeUIView(context: Context) -> CompactNativeAdUIKitView {
        let view = CompactNativeAdUIKitView()
        view.apply(nativeAd: nativeAd)
        return view
    }

    func updateUIView(_ uiView: CompactNativeAdUIKitView, context: Context) {
        uiView.apply(nativeAd: nativeAd)
    }
}

final class SmallTemplateNativeAdUIKitView: NativeAdView {
    private let adBadge = UILabel()
    private let iconViewContainer = UIImageView()
    private let headlineLabel = UILabel()
    private let bodyLabel = UILabel()
    private let callToActionLabel = UILabel()
    private let callToActionContainer = UIView()
    private let adChoicesSpacer = UIView()
    private let topRow = UIView()
    private let textStack = UIStackView()
    private let contentStack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .white
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous
        layer.borderColor = UIColor.systemGray5.cgColor
        layer.borderWidth = 1
        clipsToBounds = true

        setupViews()
        setupHierarchy()
        setupConstraints()
        registerAssetViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(nativeAd: NativeAd) {
        headlineLabel.text = nativeAd.headline
        bodyLabel.text = nativeAd.body ?? nativeAd.advertiser ?? "Small template native test ad"

        if let image = nativeAd.icon?.image {
            iconViewContainer.image = image
        } else {
            iconViewContainer.image = UIImage(named: "AppGOtrain3dLarge") ?? UIImage(named: "GOtrain3dLarge")
        }
        iconViewContainer.isHidden = false

        if let cta = nativeAd.callToAction, !cta.isEmpty {
            callToActionLabel.text = cta
            callToActionLabel.isHidden = false
        } else {
            callToActionLabel.text = nil
            callToActionLabel.isHidden = true
        }

        callToActionView?.isUserInteractionEnabled = false
        self.nativeAd = nativeAd
    }

    private func setupViews() {
        adBadge.text = "Ad"
        adBadge.font = .systemFont(ofSize: 10, weight: .bold)
        adBadge.textColor = UIColor(named: "GOGreen")
        adBadge.textAlignment = .center
        adBadge.layer.borderColor = adBadge.textColor.cgColor
        adBadge.layer.borderWidth = 1
        adBadge.layer.cornerRadius = 4
        adBadge.layer.masksToBounds = true
        adBadge.translatesAutoresizingMaskIntoConstraints = false

        adChoicesSpacer.translatesAutoresizingMaskIntoConstraints = false
        adChoicesSpacer.isUserInteractionEnabled = false
        adChoicesSpacer.backgroundColor = .clear

        topRow.translatesAutoresizingMaskIntoConstraints = false
        topRow.clipsToBounds = true

        iconViewContainer.translatesAutoresizingMaskIntoConstraints = false
        iconViewContainer.contentMode = .scaleAspectFit
        iconViewContainer.clipsToBounds = true
        iconViewContainer.layer.cornerRadius = 12
        iconViewContainer.layer.cornerCurve = .continuous
        iconViewContainer.backgroundColor = .secondarySystemBackground

        headlineLabel.font = .systemFont(ofSize: 14, weight: .bold)
        headlineLabel.textColor = .label
        headlineLabel.numberOfLines = 2
        headlineLabel.lineBreakMode = .byWordWrapping
        headlineLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        headlineLabel.setContentCompressionResistancePriority(.required, for: .vertical)

        bodyLabel.font = .systemFont(ofSize: 11, weight: .medium)
        bodyLabel.textColor = .secondaryLabel
        bodyLabel.numberOfLines = 0
        bodyLabel.lineBreakMode = .byWordWrapping
        bodyLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        bodyLabel.setContentCompressionResistancePriority(.required, for: .vertical)

        callToActionLabel.font = .systemFont(ofSize: 11, weight: .bold)
        callToActionLabel.textColor = .white
        callToActionLabel.textAlignment = .center
        callToActionLabel.backgroundColor = UIColor(named: "GOGreen")
        callToActionLabel.layer.cornerRadius = 999
        callToActionLabel.layer.masksToBounds = true
        callToActionLabel.numberOfLines = 1
        callToActionLabel.translatesAutoresizingMaskIntoConstraints = false
        callToActionLabel.setContentHuggingPriority(.required, for: .horizontal)

        callToActionContainer.translatesAutoresizingMaskIntoConstraints = false
        callToActionContainer.setContentHuggingPriority(.required, for: .horizontal)
        callToActionContainer.setContentCompressionResistancePriority(.required, for: .horizontal)

        textStack.axis = .vertical
        textStack.spacing = 4
        textStack.alignment = .fill
        textStack.distribution = .fill
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textStack.setContentHuggingPriority(.defaultLow, for: .horizontal)
    }

    private func setupHierarchy() {
        addSubview(contentStack)
        topRow.addSubview(adBadge)
        topRow.addSubview(adChoicesSpacer)
        callToActionContainer.addSubview(callToActionLabel)

        textStack.addArrangedSubview(topRow)
        textStack.addArrangedSubview(headlineLabel)
        textStack.addArrangedSubview(bodyLabel)
        textStack.addArrangedSubview(callToActionContainer)

        contentStack.axis = .horizontal
        contentStack.alignment = .top
        contentStack.spacing = 10
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(iconViewContainer)
        contentStack.addArrangedSubview(textStack)
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            contentStack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            contentStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),

            iconViewContainer.widthAnchor.constraint(equalToConstant: 60),
            iconViewContainer.heightAnchor.constraint(equalToConstant: 60),

            adBadge.leadingAnchor.constraint(equalTo: topRow.leadingAnchor),
            adBadge.topAnchor.constraint(equalTo: topRow.topAnchor),
            adBadge.widthAnchor.constraint(equalToConstant: 28),
            adBadge.heightAnchor.constraint(equalToConstant: 18),

            adChoicesSpacer.trailingAnchor.constraint(equalTo: topRow.trailingAnchor),
            adChoicesSpacer.topAnchor.constraint(equalTo: topRow.topAnchor),
            adChoicesSpacer.widthAnchor.constraint(equalToConstant: 20),
            adChoicesSpacer.heightAnchor.constraint(equalToConstant: 20),

            topRow.heightAnchor.constraint(equalToConstant: 20),

            callToActionLabel.leadingAnchor.constraint(equalTo: callToActionContainer.leadingAnchor, constant: 12),
            callToActionLabel.trailingAnchor.constraint(equalTo: callToActionContainer.trailingAnchor, constant: -12),
            callToActionLabel.topAnchor.constraint(equalTo: callToActionContainer.topAnchor),
            callToActionLabel.bottomAnchor.constraint(equalTo: callToActionContainer.bottomAnchor),
            callToActionLabel.heightAnchor.constraint(equalToConstant: 32),
            callToActionLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 64)
        ])
    }

    private func registerAssetViews() {
        headlineView = headlineLabel
        bodyView = bodyLabel
        iconView = iconViewContainer
        callToActionView = callToActionLabel
    }
}

struct SmallTemplateNativeAdCardView: UIViewRepresentable {
    let nativeAd: NativeAd

    func makeUIView(context: Context) -> SmallTemplateNativeAdUIKitView {
        let view = SmallTemplateNativeAdUIKitView()
        view.apply(nativeAd: nativeAd)
        return view
    }

    func updateUIView(_ uiView: SmallTemplateNativeAdUIKitView, context: Context) {
        uiView.apply(nativeAd: nativeAd)
    }
}

extension NativeAdViewModel: NativeAdLoaderDelegate, AdLoaderDelegate, NativeAdDelegate {
    func adLoader(_ adLoader: AdLoader, didReceive nativeAd: NativeAd) {
        logger.info("Native ad received")
        nativeAd.delegate = self
        self.nativeAd = nativeAd
        state = .loaded
    }

    func adLoaderDidFinishLoading(_ adLoader: AdLoader) {
        isLoading = false
        logger.info("Native ad loader finished")
    }

    func adLoader(_ adLoader: AdLoader, didFailToReceiveAdWithError error: Error) {
        logger.error("Native ad failed to load: \(error.localizedDescription, privacy: .public)")
        nativeAd = nil
        state = .failed(error.localizedDescription)
        isLoading = false
    }

    func nativeAdDidRecordImpression(_ nativeAd: NativeAd) {
        impressionCount += 1
        logger.info("Native ad impression recorded")
    }

    func nativeAdDidRecordClick(_ nativeAd: NativeAd) {
        clickCount += 1
        logger.info("Native ad click recorded")
    }
}

#else

@MainActor
final class AdService {
    static let shared = AdService()
    func startIfNeeded() {}
}

enum NativeAdLoadState: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}

@MainActor
final class NativeAdViewModel: ObservableObject {
    @Published private(set) var state: NativeAdLoadState = .idle
    @Published private(set) var impressionCount = 0
    @Published private(set) var clickCount = 0

    func refreshAd() {
        state = .failed("Google Mobile Ads is unavailable in this build.")
    }
}

struct AdBannerPlacementView: View {
    let placement: AdPlacement

    var body: some View {
        EmptyView()
    }
}

struct NativeAdPreviewCard: View {
    @ObservedObject var viewModel: NativeAdViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Native ad preview unavailable")
                .font(.headline)
            Text("Google Mobile Ads is unavailable in this build.")
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: AdDisplayStyle.native.previewHeight, alignment: .topLeading)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct AdMobDisplayView: View {
    let style: AdDisplayStyle

    var body: some View {
        EmptyView()
    }
}

#endif
