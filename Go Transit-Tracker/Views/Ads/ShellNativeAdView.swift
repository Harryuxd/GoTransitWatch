//
//  ShellNativeAdView.swift
//  Go Transit-Tracker
//
//  AdMob native ads drawn in the shell look. Asset views have to be UIKit views
//  registered on a `NativeAdView` for clicks and impressions to count, so the
//  layouts live in UIKit and use the same `Theme*` colour assets as `ShellTheme`.
//
//  Styles:
//  - `.row`      — sits between departures and mirrors `ShellTripScheduleRow`.
//  - `.card`     — `ShellCard` look with media, for the trip details footer.
//  - `.floating` — compact glass strip over the map (thumbnail, headline, button).
//
//  Every style registers a `MediaView` and an "Ad" badge — AdMob's native ad
//  validator requires both.
//

import SwiftUI
import UIKit
import GoogleMobileAds

enum ShellNativeAdStyle {
    case row
    case card
    case floating
}

// MARK: - SwiftUI entry points

/// Shows the ad for `placement`/`slot` when one is loaded; renders nothing otherwise.
struct ShellNativeAdSlot: View {
    let placement: AdPlacement
    var slot: Int = 0
    let style: ShellNativeAdStyle

    @ObservedObject private var ads = AdsManager.shared
    /// A fitting correction belongs to one creative at one available width.
    @State private var measurement: ShellNativeAdMeasurement?

    var body: some View {
        if let ad = ads.ad(for: placement, slot: slot) {
            VStack(alignment: .trailing, spacing: 0) {
                ShellNativeAdRepresentable(nativeAd: ad, style: style, measurement: measurement) { updated in
                    if measurement != updated { measurement = updated }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Advertisement")

                // Outside the ad view so it's never mistaken for part of the ad.
                if style != .floating {
                    ShellRemoveAdsLink()
                        .padding(.horizontal, style == .row ? ShellTheme.horizontalPadding : 0)
                        .padding(.top, style == .row ? 0 : 8)
                        .padding(.bottom, style == .row ? 10 : 0)
                }
            }
            // Refreshes a stale pool in the background; the current ad stays up.
            .onAppear { ads.ensureLoaded(placement) }
        }
    }
}

/// Small upsell under an ad: Pro removes ads.
struct ShellRemoveAdsLink: View {
    @EnvironmentObject private var entitlementManager: EntitlementManager

    var body: some View {
        Button {
            entitlementManager.presentPaywall(source: .removeAds, bypassSessionLimit: true)
        } label: {
            HStack(spacing: 3) {
                Text("Remove ads with Pro")
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(ShellTheme.accent)
        }
        .buttonStyle(.plain)
    }
}

/// Departure-board row: same insets and separators as a train row. Callers
/// check `AdsManager.ad(for:slot:)` first so an unfilled slot adds no empty row.
struct ShellDepartureAdRow: View {
    let slot: Int

    var body: some View {
        ShellNativeAdSlot(placement: .departures, slot: slot, style: .row)
            .shellScheduleListRowChrome()
    }
}

extension AdsManager {
    /// The pool slot for an ad after the departure at `index`, when one is loaded.
    func departureAdSlot(afterRowAt index: Int, rowCount: Int) -> Int? {
        guard let slot = AdsConfig.departureAdSlot(afterRowAt: index, rowCount: rowCount),
              ad(for: .departures, slot: slot) != nil else { return nil }
        return slot
    }
}

/// Floating ad over the map, with a close button that hides it for the session.
struct ShellMapFloatingAd: View {
    @ObservedObject private var ads = AdsManager.shared

    var body: some View {
        if !ads.isMapAdDismissed, ads.ad(for: .mapFloating) != nil {
            ShellNativeAdSlot(placement: .mapFloating, style: .floating)
                .frame(maxWidth: 340)
                .overlay(alignment: .topLeading) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            ads.isMapAdDismissed = true
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(ShellTheme.secondaryText)
                            .frame(width: 24, height: 24)
                            .shellGlassCircle()
                    }
                    .buttonStyle(.plain)
                    .offset(x: -8, y: -8)
                    .accessibilityLabel("Hide ad")
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

struct ShellNativeAdRepresentable: UIViewRepresentable {
    let nativeAd: NativeAd
    let style: ShellNativeAdStyle
    var measurement: ShellNativeAdMeasurement?
    var onMeasurementChange: (ShellNativeAdMeasurement) -> Void = { _ in }

    func makeUIView(context: Context) -> ShellNativeAdUIView {
        ShellNativeAdUIView(style: style)
    }

    func updateUIView(_ uiView: ShellNativeAdUIView, context: Context) {
        uiView.onFittingSizeChange = { [weak uiView] size in
            // Defer: layout can run inside a SwiftUI update.
            DispatchQueue.main.async {
                // Ignore a queued correction from a creative that was replaced.
                guard uiView?.configuredAd === nativeAd else { return }
                onMeasurementChange(ShellNativeAdMeasurement(adID: ObjectIdentifier(nativeAd), size: size))
            }
        }
        if uiView.configuredAd !== nativeAd {
            uiView.configure(with: nativeAd)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ShellNativeAdUIView, context: Context) -> CGSize? {
        let width = proposal.width ?? uiView.window?.bounds.width ?? 390
        let fitted = uiView.fittingHeight(forWidth: width)
        // A correction from another width or creative must not keep this view
        // oversized after a fold, rotation, or ad refresh.
        let correctedHeight: CGFloat
        if let measurement,
           measurement.adID == ObjectIdentifier(nativeAd),
           abs(measurement.size.width - width) < 0.5 {
            correctedHeight = measurement.size.height
        } else {
            correctedHeight = fitted
        }
        return CGSize(width: width, height: max(fitted, correctedHeight))
    }
}

struct ShellNativeAdMeasurement: Equatable {
    var adID: ObjectIdentifier
    var size: CGSize
}

// MARK: - UIKit layout

private enum AdPalette {
    static let card = UIColor(named: "ThemeCard") ?? .secondarySystemBackground
    static let cardBorder = UIColor(named: "ThemeCardBorder") ?? .separator
    static let field = UIColor(named: "ThemeField") ?? .tertiarySystemFill
    static let primaryText = UIColor(named: "ThemePrimaryText") ?? .label
    static let secondaryText = UIColor(named: "ThemeSecondaryText") ?? .secondaryLabel
    static let tertiaryText = UIColor(named: "ThemeTertiaryText") ?? .tertiaryLabel
    static let accent = UIColor(named: "ThemeAccent") ?? .tintColor
    static let accentSoft = UIColor(named: "ThemeAccentSoft") ?? .tintColor.withAlphaComponent(0.15)
    static let onAccent = UIColor(named: "ThemeOnAccent") ?? .white
}

final class ShellNativeAdUIView: NativeAdView {
    private let style: ShellNativeAdStyle

    private let headlineLabel = UILabel()
    private let bodyLabel = UILabel()
    private let advertiserLabel = UILabel()
    private let iconImageView = UIImageView()
    private let ctaButton = UIButton(type: .system)
    private let adMediaView = MediaView()
    private var mediaAspectConstraint: NSLayoutConstraint?
    /// Held until the view has its real size: AdMob counts an ad registered on a
    /// smaller-than-32pt view as invalid.
    private var pendingAd: NativeAd?
    private(set) var configuredAd: NativeAd?
    var onFittingSizeChange: ((CGSize) -> Void)?

    init(style: ShellNativeAdStyle) {
        self.style = style
        super.init(frame: .zero)
        setUpCommonViews()
        switch style {
        case .row: layoutRow()
        case .card: layoutCard()
        case .floating: layoutFloating()
        }
        headlineView = headlineLabel
        bodyView = bodyLabel
        advertiserView = advertiserLabel
        // The floating pill shows the media instead of the icon.
        if style != .floating { iconView = iconImageView }
        callToActionView = ctaButton
        mediaView = adMediaView
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with ad: NativeAd) {
        headlineLabel.text = ad.headline

        bodyLabel.text = ad.body
        bodyLabel.isHidden = (ad.body ?? "").isEmpty

        advertiserLabel.text = ad.advertiser
        advertiserLabel.isHidden = (ad.advertiser ?? "").isEmpty

        iconImageView.image = ad.icon?.image
        iconImageView.isHidden = ad.icon?.image == nil
        if style == .row {
            // Keep the countdown column width so the ad lines up with train rows;
            // without an icon the column stays empty rather than showing a grey tile.
            iconImageView.isHidden = false
            iconImageView.backgroundColor = .clear
        }

        var config = ctaButton.configuration
        config?.attributedTitle = AttributedString(
            ad.callToAction ?? "Learn more",
            attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: style == .card ? 16 : 13, weight: .semibold)])
        )
        ctaButton.configuration = config
        ctaButton.isHidden = ad.callToAction == nil && style != .card

        adMediaView.mediaContent = ad.mediaContent
        if style != .floating {
            // Floating keeps a fixed square; the others follow the creative.
            let ratio = ad.mediaContent.aspectRatio > 0 ? ad.mediaContent.aspectRatio : 16.0 / 9.0
            mediaAspectConstraint?.isActive = false
            mediaAspectConstraint = adMediaView.heightAnchor.constraint(equalTo: adMediaView.widthAnchor, multiplier: 1 / ratio)
            mediaAspectConstraint?.priority = .defaultHigh
            mediaAspectConstraint?.isActive = true
        }

        configuredAd = ad
        pendingAd = ad
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    func fittingHeight(forWidth width: CGFloat) -> CGFloat {
        let fitted = systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        return ceil(fitted.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }

        // Content taller than the frame SwiftUI gave us would put assets outside
        // the ad view, which AdMob rejects — ask for the real height first.
        let needed = fittingHeight(forWidth: bounds.width)
        if abs(needed - bounds.height) > 0.5 {
            // Report shrinkage too, so an earlier correction can be released.
            onFittingSizeChange?(CGSize(width: bounds.width, height: needed))
            if needed > bounds.height { return }
        }

        // Assigning the ad registers the asset views for tracking.
        if let ad = pendingAd, bounds.width >= 32, bounds.height >= 32 {
            pendingAd = nil
            nativeAd = ad
        }
    }

    // MARK: Shared pieces

    private func setUpCommonViews() {
        headlineLabel.textColor = AdPalette.primaryText
        headlineLabel.adjustsFontForContentSizeCategory = true

        bodyLabel.textColor = AdPalette.secondaryText
        bodyLabel.adjustsFontForContentSizeCategory = true

        advertiserLabel.textColor = AdPalette.secondaryText
        advertiserLabel.font = .systemFont(ofSize: 12, weight: .medium)
        advertiserLabel.numberOfLines = 1

        iconImageView.contentMode = .scaleAspectFill
        iconImageView.clipsToBounds = true
        iconImageView.layer.cornerCurve = .continuous

        var config = UIButton.Configuration.filled()
        config.cornerStyle = .capsule
        config.baseBackgroundColor = style == .card ? AdPalette.accent : AdPalette.accentSoft
        config.baseForegroundColor = style == .card ? AdPalette.onAccent : AdPalette.accent
        config.contentInsets = style == .card
            ? NSDirectionalEdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20)
            : NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        ctaButton.configuration = config
        // The ad view handles the tap so the click is attributed.
        ctaButton.isUserInteractionEnabled = false
        ctaButton.setContentHuggingPriority(.required, for: .horizontal)
        ctaButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        adMediaView.clipsToBounds = true
        adMediaView.layer.cornerRadius = 12
        adMediaView.layer.cornerCurve = .continuous
        adMediaView.contentMode = .scaleAspectFill
        if style != .floating {
            // Wide creatives and narrow Duo panes must still leave enough
            // height for video. The preferred aspect ratio can yield to this.
            adMediaView.heightAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true
        }
    }

    private func adAttributionBadge() -> UIView {
        let label = PaddedLabel(insets: UIEdgeInsets(top: 2, left: 6, bottom: 2, right: 6))
        label.text = "Ad"
        label.font = .systemFont(ofSize: 10, weight: .bold)
        label.textColor = AdPalette.secondaryText
        label.backgroundColor = AdPalette.field
        label.layer.cornerRadius = 4
        label.layer.cornerCurve = .continuous
        label.clipsToBounds = true
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        return label
    }

    private func pin(_ content: UIView, insets: UIEdgeInsets) {
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor, constant: insets.top),
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: insets.left),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -insets.right),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -insets.bottom),
        ])
    }

    // MARK: Row (departure boards)

    /// Accent bar · 75pt icon column · text column — the `ShellTripScheduleRow` grid.
    private func layoutRow() {
        backgroundColor = .clear

        headlineLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        headlineLabel.numberOfLines = 2
        bodyLabel.font = .systemFont(ofSize: 13)
        bodyLabel.numberOfLines = 2

        let accentBar = UIView()
        accentBar.backgroundColor = AdPalette.tertiaryText.withAlphaComponent(0.35)
        accentBar.layer.cornerRadius = 2
        accentBar.translatesAutoresizingMaskIntoConstraints = false
        accentBar.widthAnchor.constraint(equalToConstant: ShellTripListLayout.accentBarWidth).isActive = true

        iconImageView.layer.cornerRadius = 12
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconImageView.widthAnchor.constraint(equalToConstant: 48),
            iconImageView.heightAnchor.constraint(equalToConstant: 48),
        ])
        let iconColumn = UIView()
        iconColumn.translatesAutoresizingMaskIntoConstraints = false
        iconColumn.addSubview(iconImageView)
        NSLayoutConstraint.activate([
            iconColumn.widthAnchor.constraint(equalToConstant: ShellTripListLayout.countdownWidth),
            iconImageView.centerXAnchor.constraint(equalTo: iconColumn.centerXAnchor),
            iconImageView.topAnchor.constraint(equalTo: iconColumn.topAnchor, constant: 4),
            iconImageView.bottomAnchor.constraint(lessThanOrEqualTo: iconColumn.bottomAnchor),
        ])

        let badgeRow = UIStackView(arrangedSubviews: [adAttributionBadge(), advertiserLabel])
        badgeRow.axis = .horizontal
        badgeRow.spacing = 7
        badgeRow.alignment = .center

        let ctaRow = UIStackView(arrangedSubviews: [ctaButton, UIView()])
        ctaRow.axis = .horizontal

        let textColumn = UIStackView(arrangedSubviews: [badgeRow, headlineLabel, bodyLabel, adMediaView, ctaRow])
        textColumn.axis = .vertical
        textColumn.spacing = 6
        textColumn.setCustomSpacing(10, after: bodyLabel)
        textColumn.setCustomSpacing(10, after: adMediaView)

        let row = UIStackView(arrangedSubviews: [accentBar, iconColumn, textColumn])
        row.axis = .horizontal
        row.alignment = .fill
        row.spacing = ShellTripListLayout.accentBarSpacing
        row.setCustomSpacing(4, after: iconColumn)

        // Leave room on the trailing edge for the AdChoices icon.
        pin(row, insets: UIEdgeInsets(top: 12, left: ShellTheme.horizontalPadding, bottom: 12, right: ShellTheme.horizontalPadding + 16))
    }

    // MARK: Card (trip details footer)

    private func layoutCard() {
        backgroundColor = AdPalette.card
        layer.cornerRadius = ShellTheme.cardRadius
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = AdPalette.cardBorder.cgColor
        clipsToBounds = true

        headlineLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        headlineLabel.numberOfLines = 2
        bodyLabel.font = .systemFont(ofSize: 14)
        bodyLabel.numberOfLines = 3

        iconImageView.layer.cornerRadius = 10
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconImageView.widthAnchor.constraint(equalToConstant: 40),
            iconImageView.heightAnchor.constraint(equalToConstant: 40),
        ])

        let titleStack = UIStackView(arrangedSubviews: [headlineLabel, advertiserLabel])
        titleStack.axis = .vertical
        titleStack.spacing = 2

        let titleRow = UIStackView(arrangedSubviews: [iconImageView, titleStack])
        titleRow.axis = .horizontal
        titleRow.spacing = 12
        titleRow.alignment = .center

        let header = UIStackView(arrangedSubviews: [adAttributionBadge(), UIView()])
        header.axis = .horizontal
        header.spacing = 8
        header.alignment = .center

        let stack = UIStackView(arrangedSubviews: [header, adMediaView, titleRow, bodyLabel, ctaButton])
        stack.axis = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(14, after: bodyLabel)

        pin(stack, insets: UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16))

        // CGColor borders don't follow light/dark on their own.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: ShellNativeAdUIView, _) in
            view.layer.borderColor = AdPalette.cardBorder.resolvedColor(with: view.traitCollection).cgColor
        }
    }

    // MARK: Floating (map)

    private func layoutFloating() {
        backgroundColor = .clear
        let background: UIVisualEffectView
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            background = UIVisualEffectView(effect: UIGlassEffect())
        } else {
            background = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        }
        #else
        background = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        #endif
        background.layer.cornerRadius = 22
        background.layer.cornerCurve = .continuous
        background.clipsToBounds = true
        background.isUserInteractionEnabled = false
        background.translatesAutoresizingMaskIntoConstraints = false
        addSubview(background)
        NSLayoutConstraint.activate([
            background.topAnchor.constraint(equalTo: topAnchor),
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
            background.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        headlineLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        headlineLabel.numberOfLines = 2
        bodyLabel.isHidden = true

        // Compact thumbnail — fine for images; the map's ad unit is image-only
        // because video needs a 120pt MediaView.
        adMediaView.layer.cornerRadius = 10
        adMediaView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            adMediaView.widthAnchor.constraint(equalToConstant: 56),
            adMediaView.heightAnchor.constraint(equalToConstant: 56),
        ])

        let badgeRow = UIStackView(arrangedSubviews: [adAttributionBadge(), advertiserLabel])
        badgeRow.axis = .horizontal
        badgeRow.spacing = 6
        badgeRow.alignment = .center

        let textColumn = UIStackView(arrangedSubviews: [badgeRow, headlineLabel])
        textColumn.axis = .vertical
        textColumn.spacing = 3

        let row = UIStackView(arrangedSubviews: [adMediaView, textColumn, ctaButton])
        row.axis = .horizontal
        row.spacing = 10
        row.alignment = .center

        // Trailing room for the AdChoices icon in the top-right corner.
        pin(row, insets: UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 24))
    }
}

/// Small label with padding, for the "Ad" attribution badge.
private final class PaddedLabel: UILabel {
    private let insets: UIEdgeInsets

    init(insets: UIEdgeInsets) {
        self.insets = insets
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right, height: size.height + insets.top + insets.bottom)
    }
}
