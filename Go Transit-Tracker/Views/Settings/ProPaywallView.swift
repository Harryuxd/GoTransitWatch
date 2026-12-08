import SwiftUI
import StoreKit

//
//  ProPaywallView.swift
//  Gold paywall chrome, benefit list, monthly/yearly/lifetime plans, and purchase CTA.
//

struct ProPaywallView: View {
    private enum SelectedPlan: Equatable {
        case monthly
        case yearly
        case lifetime
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var entitlementManager: EntitlementManager

    let source: PurchaseSource

    @State private var message: String?
    @State private var isRestoring = false
    @State private var presentedLegalDocument: LegalDocument?
    @State private var selectedPlan: SelectedPlan = .yearly
    @State private var isProcessingPurchase = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                paywallTopBar

                ScrollView {
                    paywallContent
                        .padding(20)
                        .padding(.bottom, 12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                floatingPurchaseBar
                    .fixedSize(horizontal: false, vertical: true)
            }
            .background(
                ZStack {
                    Rectangle()
                        .fill(paywallBackground)
                        .ignoresSafeArea()

                    RadialGradient(
                        colors: [
                            lifetimeAccent.opacity(0.55),
                            Color.clear
                        ],
                        center: .topTrailing,
                        startRadius: 40,
                        endRadius: 340
                    )
                    .ignoresSafeArea()
                }
            )
            .toolbar(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .shellSheet(item: $presentedLegalDocument) { document in
            LegalDocumentView(document: document)
                .presentationBackground(Color.white)
        }
        .onAppear {
            AppAnalytics.logScreenView(.paywall)
            AppAnalytics.logEvent(.paywallView(source: source.rawValue))
            if entitlementManager.hasLifetimePurchase {
                selectedPlan = .lifetime
            }
        }
        .task { await entitlementManager.loadProducts() }
        .onChange(of: selectedPlan) { _, _ in message = nil }
    }

    /// Editorial paywall: headline, comparison table, plans, restore/legal.
    private var paywallContent: some View {
        VStack(alignment: .leading, spacing: 24) {
            editorialHero
            comparisonSection
            planSelectionSection
        }
    }

    @ViewBuilder
    private var messageText: some View {
        if let message = message ?? entitlementManager.productLoadMessage {
            Text(message)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(bodyTextColor)
        }
    }

    // MARK: - Hero

    private var editorialHero: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("GO further\nwith Pro")
                .font(.system(size: 44, weight: .black, design: .rounded))
                .foregroundStyle(heroTitleColor)
                .fixedSize(horizontal: false, vertical: true)
            TimelineView(.periodic(from: .now, by: 60)) { _ in
                Text(heroSubtitle)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(heroSubtitleColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var heroSubtitle: String {
        if entitlementManager.isInGracePeriod, let end = entitlementManager.gracePeriodEndsAt {
            let endText = end.formatted(date: .abbreviated, time: .omitted)
            let days = entitlementManager.graceDaysRemaining
            let remaining = days == 1 ? String(localized: "1 day left") : String(localized: "\(days) days left")
            return String(localized: "\(remaining) in your free Pro preview. Ends \(endText). Subscribe or unlock lifetime to keep Pro features.")
        }
        if let trial = yearlyTrialDurationText {
            return String(localized: "Try every Pro feature free for \(trial). Remove ads, unlock platform numbers, track trips and more.", comment: "Paywall hero subtitle when the yearly plan has a free trial. %@ is a duration such as '1 month'.")
        }
        return String(localized: "Remove ads, unlock platform numbers, track trips and more.", comment: "Paywall hero subtitle under the 'GO further with Pro' headline. Keep it short: one line of three Pro perks.")
    }

    /// "1 month" when this Apple Account can start the yearly plan's free trial.
    private var yearlyTrialDurationText: String? {
        entitlementManager.yearlyFreeTrialPeriod.map { EntitlementManager.freeTrialDurationText($0) }
    }

    /// "1 month free, then $19.99/year" — the price that will be charged stays in view.
    private var yearlyTrialTermsText: String? {
        guard let trial = yearlyTrialDurationText, let product = entitlementManager.yearlyProduct else { return nil }
        return String(localized: "\(trial) free, then \(product.displayPrice)/year", comment: "Free trial terms under the paywall button and on the yearly plan. First %@ is a duration such as '1 month', second is the yearly price.")
    }

    private var comparisonSection: some View {
        PaywallComparisonTable(style: comparisonTableStyle)
    }

    private var comparisonTableStyle: PaywallComparisonTable.Style {
        PaywallComparisonTable.Style(
            sectionTitleColor: sectionTitleColor,
            bodyTextColor: bodyTextColor,
            includedColor: lifetimeHighlight,
            excludedColor: bodyTextColor.opacity(0.5),
            proColumnFill: lifetimeHighlight.opacity(0.12),
            cardFill: benefitCardFill,
            dividerColor: lifetimeHighlight.opacity(0.14)
        )
    }

    private var planSelectionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Choose your plan")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(sectionTitleColor)
                Spacer()
                Text("LAUNCH SALE")
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.lime, in: Capsule())
            }

            Button {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                    selectedPlan = .lifetime
                }
            } label: {
                planCard(
                    title: "Pro Lifetime",
                    subtitle: "Pay once for permanent access with no renewal.",
                    priceLabel: priceLabel(for: entitlementManager.lifetimeProduct),
                    badge: "One-time",
                    isSelected: selectedPlan == .lifetime
                )
            }
            .buttonStyle(.plain)
            .disabled(entitlementManager.isPurchasing)

            Button {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                    selectedPlan = .yearly
                }
            } label: {
                planCard(
                    title: "Pro Yearly",
                    subtitle: yearlyTrialTermsText.map {
                        String(localized: "\($0). Cancel anytime in Settings.", comment: "Yearly plan card subtitle with a free trial. %@ is the trial terms, e.g. '1 month free, then $19.99/year'.")
                    } ?? "Auto-renews yearly. Cancel anytime in Settings.",
                    priceLabel: priceLabel(for: entitlementManager.yearlyProduct, period: "/year"),
                    badge: yearlyTrialDurationText.map {
                        String(localized: "\($0) free", comment: "Yearly plan badge for the free trial, e.g. '1 month free'. Keep very short.")
                    } ?? "Best value",
                    isSelected: selectedPlan == .yearly
                )
            }
            .buttonStyle(.plain)
            .disabled(entitlementManager.isPurchasing)

            Button {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                    selectedPlan = .monthly
                }
            } label: {
                planCard(
                    title: "Pro Monthly",
                    subtitle: "Auto-renews monthly. Cancel anytime in Settings.",
                    priceLabel: priceLabel(for: entitlementManager.monthlyProduct, period: "/month"),
                    badge: "Flexible",
                    isSelected: selectedPlan == .monthly
                )
            }
            .buttonStyle(.plain)
            .disabled(entitlementManager.isPurchasing)

            restoreButton
            legalAndDisclosureSection
        }
    }

    /// Fixed bottom bar: long ink fade into the gold Continue CTA (no hard cut above the button).
    private var floatingPurchaseBar: some View {
        VStack(spacing: 10) {
            messageText
                .multilineTextAlignment(.center)
            purchaseButton
            if selectedPlan == .yearly, let terms = yearlyTrialTermsText {
                Text(terms)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(bodyTextColor)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("paywall.trialTerms")
            }
        }
            .padding(.horizontal, 20)
            .padding(.top, 64)
            .padding(.bottom, 12)
            .background(alignment: .bottom) {
                LinearGradient(
                    stops: [
                        .init(color: lifetimeBackgroundTop.opacity(0), location: 0),
                        .init(color: lifetimeBackgroundTop.opacity(0.35), location: 0.38),
                        .init(color: lifetimeBackgroundTop.opacity(0.82), location: 0.72),
                        .init(color: lifetimeBackgroundTop, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: .bottom)
            }
    }

    private var purchaseButton: some View {
        Button {
            Task {
                guard !isProcessingPurchase else { return }
                isProcessingPurchase = true
                defer { isProcessingPurchase = false }
                message = nil
                if selectedProduct == nil {
                    await entitlementManager.loadProducts()
                    if selectedProduct == nil {
                        message = String(localized: "This plan is temporarily unavailable. Please try again shortly.")
                    }
                    return
                }
                switch selectedPlan {
                case .lifetime:
                    await purchaseLifetime()
                case .yearly:
                    await purchaseYearly()
                case .monthly:
                    await purchaseMonthly()
                }
            }
        } label: {
            HStack {
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    if entitlementManager.isPurchasing || entitlementManager.isLoadingProducts || isProcessingPurchase {
                        ProgressView()
                            .tint(lifetimeBackgroundStart)
                    }
                    Text(purchaseButtonTitle)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(lifetimeButtonText)
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .background {
                Capsule(style: .continuous)
                    .fill(AnyShapeStyle(lifetimeButtonFill))
            }
            .overlay {
                Capsule(style: .continuous)
                    .stroke(lifetimeAccent.opacity(0.35), lineWidth: 1)
            }
            .shadow(color: lifetimeAccent.opacity(0.25), radius: 18, y: 10)
        }
        .buttonStyle(.plain)
        .disabled(entitlementManager.isPurchasing || entitlementManager.isLoadingProducts || isProcessingPurchase)
        .accessibilityIdentifier("paywall.continue")
    }

    private var restoreButton: some View {
        Button {
            Task { await restorePurchases() }
        } label: {
            HStack {
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    if isRestoring {
                        ProgressView()
                            .tint(restoreAccentColor)
                    }
                    Text("Restore purchases")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.center)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(restoreAccentColor)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.12))
            }
            .overlay {
                Capsule(style: .continuous)
                    .stroke(Color.white.opacity(0.25), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(isRestoring)
    }

    private var legalAndDisclosureSection: some View {
        Group {
            if entitlementManager.shouldShowManageSubscription, let manageURL = entitlementManager.manageSubscriptionsURL {
                Button("Manage subscription") {
                    openURL(manageURL)
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(sectionTitleColor)
            }

            if entitlementManager.hasLifetimePurchase {
                Text("GO transit watch Pro Lifetime is active on this Apple Account.")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(bodyTextColor)
            }

            Text(subscriptionDisclosureText)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(bodyTextColor)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 16) {
                Button("Privacy Policy") {
                    presentedLegalDocument = .privacyPolicy
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(sectionTitleColor)

                Button("Terms & Support") {
                    presentedLegalDocument = .termsAndSupport
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(sectionTitleColor)
            }

        }
    }

    /// In-content header (not `toolbar`) so the close control matches other sheets
    /// without NavigationStack layering an extra glass/chrome pass on top.
    private var paywallTopBar: some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                ShellHaptics.heavyImpact()
                entitlementManager.dismissPaywall()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(closeButtonColor)
                    .frame(width: 46, height: 46)
                    .background(closeButtonFill, in: Circle())
                    .overlay {
                        Circle().stroke(closeButtonStroke, lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("paywall.close")

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func planCard(title: String, subtitle: String, originalPrice: String? = nil, priceLabel: String, badge: String, isSelected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(LocalizedStringKey(title))
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(sectionTitleColor)
                    Text(LocalizedStringKey(subtitle))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(bodyTextColor)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 12)

                Text(LocalizedStringKey(badge))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(isSelected ? selectedBadgeTextColor : bodyTextColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background {
                        Capsule(style: .continuous)
                            .fill(isSelected ? AnyShapeStyle(selectedBadgeFill) : AnyShapeStyle(Color.paper.opacity(0.08)))
                    }
            }

            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(isLoadingPrices ? "$00.00/month" : priceLabel)
                        .font(.system(size: 20, weight: .black, design: .rounded))
                        .foregroundStyle(priceTextColor)
                        // Price-shaped placeholder instead of String(localized: "Loading price…") text.
                        .redacted(reason: isLoadingPrices ? .placeholder : [])
                        .shimmering(active: isLoadingPrices)
                        .accessibilityLabel(isLoadingPrices ? String(localized: "Loading price…") : priceLabel)

                    if let originalPrice {
                        Text(originalPrice)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(bodyTextColor.opacity(0.55))
                            .strikethrough(true, color: Color.red.opacity(0.8))
                    }
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isSelected ? selectedIndicatorColor : bodyTextColor.opacity(0.7))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(isSelected ? AnyShapeStyle(selectedPlanCardFill) : AnyShapeStyle(unselectedPlanCardFill))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(isSelected ? selectedBorderColor : Color.paper.opacity(0.08), lineWidth: isSelected ? 1.5 : 1)
        }
        .shadow(color: isSelected ? selectedShadowColor : Color.clear, radius: 24, y: 10)
    }

    private var purchaseButtonTitle: String {
        if entitlementManager.isLoadingProducts || !entitlementManager.hasLoadedProducts { return String(localized: "Loading prices…") }
        if isProcessingPurchase || entitlementManager.isPurchasing { return String(localized: "Connecting…") }
        if selectedProduct == nil { return String(localized: "Retry loading prices") }
        if selectedPlan == .yearly, yearlyTrialDurationText != nil {
            return String(localized: "Start free trial", comment: "Paywall button that starts the yearly plan's free trial through Apple.")
        }
        return String(localized: "Continue")
    }

    private var selectedProduct: Product? {
        switch selectedPlan {
        case .monthly: return entitlementManager.monthlyProduct
        case .yearly: return entitlementManager.yearlyProduct
        case .lifetime: return entitlementManager.lifetimeProduct
        }
    }

    private var isLoadingPrices: Bool {
        entitlementManager.isLoadingProducts || !entitlementManager.hasLoadedProducts
    }

    private func priceLabel(for product: Product?, period: String = "") -> String {
        if let product { return product.displayPrice + period }
        return entitlementManager.isLoadingProducts || !entitlementManager.hasLoadedProducts
            ? String(localized: "Loading price…") : String(localized: "Price unavailable")
    }

    @MainActor
    private func purchaseMonthly() async {
        AppAnalytics.logEvent(.paywallPlanSelected(plan: "monthly"))
        switch await entitlementManager.purchaseMonthlyPro() {
        case .success:
            AppAnalytics.logEvent(.paywallPurchaseSuccess(plan: "monthly"))
            entitlementManager.dismissPaywall()
            dismiss()
        case .failure(let error):
            handlePurchaseFailure(error)
        }
    }

    @MainActor
    private func purchaseYearly() async {
        // "yearly_trial" separates free-trial starts from paid yearly purchases in PostHog.
        let plan = yearlyTrialDurationText == nil ? "yearly" : "yearly_trial"
        AppAnalytics.logEvent(.paywallPlanSelected(plan: plan))
        switch await entitlementManager.purchaseYearlyPro() {
        case .success:
            AppAnalytics.logEvent(.paywallPurchaseSuccess(plan: plan))
            entitlementManager.dismissPaywall()
            dismiss()
        case .failure(let error):
            handlePurchaseFailure(error)
        }
    }

    @MainActor
    private func purchaseLifetime() async {
        AppAnalytics.logEvent(.paywallPlanSelected(plan: "lifetime"))
        switch await entitlementManager.purchaseLifetimePro() {
        case .success:
            AppAnalytics.logEvent(.paywallPurchaseSuccess(plan: "lifetime"))
            entitlementManager.dismissPaywall()
            dismiss()
        case .failure(let error):
            handlePurchaseFailure(error)
        }
    }

    private func handlePurchaseFailure(_ error: Error) {
        if let purchaseError = error as? StoreKitPurchaseError, purchaseError == .cancelled {
            AppAnalytics.logEvent(.paywallPurchaseCancelled)
            message = nil
        } else {
            message = error.localizedDescription
        }
    }

    @MainActor
    private func restorePurchases() async {
        isRestoring = true
        defer { isRestoring = false }

        switch await entitlementManager.restorePurchases() {
        case .success:
            message = String(localized: "Purchases restored.")
            if entitlementManager.isProActive {
                entitlementManager.dismissPaywall()
                dismiss()
            }
        case .failure(let error):
            message = error.localizedDescription
        }
    }

    private var subscriptionDisclosureText: String {
        let monthly = entitlementManager.monthlyProduct.map { String(localized: "Monthly (\($0.displayPrice)/month)") } ?? String(localized: "Monthly")
        let yearly = entitlementManager.yearlyProduct.map { String(localized: "Yearly (\($0.displayPrice)/year)") } ?? String(localized: "Yearly")
        let lifetime = entitlementManager.lifetimeProduct.map { String(localized: "a one-time purchase for \($0.displayPrice)") } ?? String(localized: "a one-time purchase")
        let base = String(localized: "GO transit watch Pro \(monthly) and \(yearly) are auto-renewing subscriptions. Your Apple Account is charged each period unless you cancel at least 24 hours before renewal. GO transit watch Pro Lifetime is \(lifetime). Payment is charged to your Apple Account. Manage or cancel subscriptions in Settings > Apple Account > Subscriptions.")
        guard let trial = yearlyTrialDurationText, let product = entitlementManager.yearlyProduct else { return base }
        let trialTerms = String(localized: "The Yearly plan starts with a free trial of \(trial). Unless you cancel at least 24 hours before the trial ends, it becomes a paid subscription and \(product.displayPrice) is charged to your Apple Account.", comment: "Paywall legal disclosure for the yearly free trial. First %@ is a duration such as '1 month', second is the yearly price.")
        return trialTerms + " " + base
    }

    private var paywallBackground: some ShapeStyle {
        AnyShapeStyle(
            LinearGradient(
                colors: [
                    lifetimeBackgroundTop,
                    lifetimeBackgroundStart,
                    lifetimeBackgroundEnd
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private var closeButtonColor: Color {
        lifetimeHighlight.opacity(0.95)
    }

    /// Circular bordered close button to match the shell's header buttons
    /// (`ShellSubpageHeader` / `ShellHeaderCircleButton`).
    private var closeButtonFill: Color {
        lifetimeHighlight.opacity(0.12)
    }

    private var closeButtonStroke: Color {
        lifetimeHighlight.opacity(0.3)
    }

    private var heroTitleColor: Color {
        Color("LifetimeTitle")
    }

    private var heroSubtitleColor: Color {
        Color("LifetimeSubtitle")
    }

    private var sectionTitleColor: Color {
        Color("LifetimePrice")
    }

    private var bodyTextColor: Color {
        Color("LifetimeDetail")
    }

    private var benefitCardFill: Color {
        Color.black.opacity(0.22)
    }

    private var priceTextColor: Color {
        lifetimeHighlight
    }

    private var restoreAccentColor: Color {
        Color("LifetimeButtonText")
    }

    private var selectedBadgeFill: LinearGradient {
        LinearGradient(
            colors: [lifetimeHighlight, lifetimeAccent],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private var selectedBadgeTextColor: Color {
        lifetimeBackgroundTop
    }

    private var selectedPlanCardFill: LinearGradient {
        LinearGradient(
            colors: [Color.white.opacity(0.12), lifetimeAccent.opacity(0.18)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var unselectedPlanCardFill: Color {
        Color.black.opacity(0.18)
    }

    private var selectedBorderColor: Color {
        lifetimeHighlight.opacity(0.9)
    }

    private var selectedIndicatorColor: Color {
        lifetimeHighlight
    }

    private var selectedShadowColor: Color {
        lifetimeAccent.opacity(0.28)
    }

    private var lifetimeButtonFill: LinearGradient {
        LinearGradient(
            colors: [
                Color("LifetimeGradientLight"),
                Color("LifetimeGradientDark")
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var lifetimeBackgroundTop: Color {
        Color("LifetimeInk")
    }

    private var lifetimeBackgroundStart: Color {
        Color("LifetimeDeepBrown")
    }

    private var lifetimeBackgroundEnd: Color {
        Color("LifetimeBronze")
    }

    private var lifetimeAccent: Color {
        Color("LifetimeGold")
    }

    private var lifetimeHighlight: Color {
        Color("LifetimeHighlight")
    }

    private var lifetimeButtonText: Color {
        Color("LifetimeShadow")
    }
}
