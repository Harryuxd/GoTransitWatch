import SwiftUI
import StoreKit

//
//  ProPaywallView.swift
//  Ink canvas, benefit list, yearly/lifetime plans, and one lime purchase CTA.
//  Debug StoreKit diagnostics are DEBUG-only and never shown in release builds.
//

struct ProPaywallView: View {
    private enum SelectedPlan {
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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    heroSection
                    benefitsSection
                    planSelectionSection

                    if let message {
                        Text(message)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(bodyTextColor)
                    }
                }
                .padding(20)
            }
            .background(
                ZStack {
                    Rectangle()
                        .fill(paywallBackground)
                        .ignoresSafeArea()

                    if selectedPlan == .lifetime {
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
                }
            )
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("GO Rider Pro")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(sectionTitleColor)
                }
            }
            .toolbarBackground(toolbarBackgroundColor, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .toolbarColorScheme(.dark, for: .navigationBar)
        .sheet(item: $presentedLegalDocument) { document in
            LegalDocumentView(document: document)
        }
        .onAppear {
            if entitlementManager.hasLifetimePurchase {
                selectedPlan = .lifetime
            }
        }
    }

    private var heroSection: some View {
        VStack(spacing: 18) {
            Image(selectedPlan == .lifetime ? "LifetimeSub" : "AppGOtrain3dLarge")
                .resizable()
                .scaledToFit()
                .frame(maxWidth: selectedPlan == .lifetime ? 320 : 280, maxHeight: selectedPlan == .lifetime ? 220 : 180)
                .frame(maxWidth: .infinity)
                .shadow(color: selectedPlan == .lifetime ? lifetimeAccent.opacity(0.35) : Color.black.opacity(0.18), radius: 30, y: 12)

            Text("Unlock GO Rider Pro")
                .font(.system(size: 32, weight: .black, design: .rounded))
                .foregroundStyle(heroTitleColor)

            Text(heroSubtitle)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(heroSubtitleColor)
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
    }

    private var heroSubtitle: String {
        if selectedPlan == .lifetime {
            return "One-time unlock for widgets, platform numbers, trip reminders, and train tracking."
        }
        if entitlementManager.isInGracePeriod, let end = entitlementManager.gracePeriodEndsAt {
            let endText = end.formatted(date: .abbreviated, time: .omitted)
            return "Your first month of full access ends \(endText). Subscribe yearly or unlock lifetime to keep Pro features."
        }
        return "Subscribe yearly or unlock lifetime for widgets, platform numbers, trip reminders, and train tracking."
    }

    private var benefitsSection: some View {
        VStack(spacing: 12) {
            benefitRow(icon: "square.grid.2x2.fill", title: "Home Screen widgets", detail: "Put your route on the Home Screen with live departures and platform status.")
            benefitRow(icon: "tram.fill.tunnel", title: "Platform numbers", detail: "See confirmed and scheduled platform numbers across departures and trip details.")
            benefitRow(icon: "bell.badge.fill", title: "Trip reminders", detail: "Get leave-soon notifications and reminder Live Activities before departure.")
            benefitRow(icon: "star.fill", title: "Train tracking", detail: "Star trains on the Tracked tab and follow them with Live Activities until arrival.")
        }
    }

    private var planSelectionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Choose your plan")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(sectionTitleColor)

            Button {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                    selectedPlan = .yearly
                }
            } label: {
                planCard(
                    title: "GO Rider Pro Yearly",
                    subtitle: "Auto-renews each year. Cancel anytime in Settings.",
                    priceLabel: entitlementManager.yearlyProduct.map { "\($0.displayPrice)/year" } ?? "$10/year",
                    badge: "Best value",
                    isSelected: selectedPlan == .yearly
                )
            }
            .buttonStyle(.plain)
            .disabled(entitlementManager.isPurchasing)

            Button {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                    selectedPlan = .lifetime
                }
            } label: {
                planCard(
                    title: "GO Rider Pro Lifetime",
                    subtitle: "Pay once for permanent access with no renewal.",
                    priceLabel: entitlementManager.lifetimeProduct?.displayPrice ?? "$30",
                    badge: "Gold tier",
                    isSelected: selectedPlan == .lifetime
                )
            }
            .buttonStyle(.plain)
            .disabled(entitlementManager.isPurchasing)

            purchaseButton
            restoreButton
            legalAndDisclosureSection
        }
    }

    private var purchaseButton: some View {
        Button {
            Task {
                if selectedPlan == .lifetime {
                    await purchaseLifetime()
                } else {
                    await purchaseYearly()
                }
            }
        } label: {
            HStack {
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    if entitlementManager.isPurchasing {
                        ProgressView()
                            .tint(selectedPlan == .lifetime ? lifetimeBackgroundStart : Color.lime)
                    }
                    Text(selectedPlan == .lifetime ? entitlementManager.lifetimePurchaseButtonTitle : entitlementManager.yearlyPurchaseButtonTitle)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(selectedPlan == .lifetime ? lifetimeButtonText : Color.ink)
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .background {
                Capsule(style: .continuous)
                    .fill(selectedPlan == .lifetime ? AnyShapeStyle(lifetimeButtonFill) : AnyShapeStyle(Color.lime))
            }
            .overlay {
                Capsule(style: .continuous)
                    .stroke(selectedPlan == .lifetime ? lifetimeAccent.opacity(0.35) : Color.white.opacity(0.18), lineWidth: 1)
            }
            .shadow(color: selectedPlan == .lifetime ? lifetimeAccent.opacity(0.25) : Color.black.opacity(0.12), radius: 18, y: 10)
        }
        .buttonStyle(.plain)
        .disabled(entitlementManager.isPurchasing)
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
                    .fill(Color.white.opacity(selectedPlan == .lifetime ? 0.12 : 0.18))
            }
            .overlay {
                Capsule(style: .continuous)
                    .stroke(Color.white.opacity(selectedPlan == .lifetime ? 0.25 : 0.18), lineWidth: 1)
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
                Text("GO Rider Pro Lifetime is active on this Apple Account.")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(bodyTextColor)
            }

            if entitlementManager.isInGracePeriod {
                Text("New installs get full Pro access for the first 30 days automatically — no signup required. After that, subscribe or buy lifetime to keep Pro features.")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(bodyTextColor)
                    .fixedSize(horizontal: false, vertical: true)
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

            #if DEBUG
            Text(entitlementManager.storeKitDebugMessage)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(bodyTextColor.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            #endif
        }
    }

    private func benefitRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(selectedPlan == .lifetime ? lifetimeHighlight : .white)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(sectionTitleColor)
                Text(detail)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(bodyTextColor)
            }
            Spacer()
        }
        .padding(14)
        .background(benefitCardFill)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(selectedPlan == .lifetime ? lifetimeHighlight.opacity(0.14) : Color.white.opacity(0.08), lineWidth: 1)
        }
    }

    private func planCard(title: String, subtitle: String, priceLabel: String, badge: String, isSelected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(sectionTitleColor)
                    Text(subtitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(bodyTextColor)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 12)

                Text(badge)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(isSelected ? selectedBadgeTextColor : bodyTextColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background {
                        Capsule(style: .continuous)
                            .fill(isSelected ? AnyShapeStyle(selectedBadgeFill) : AnyShapeStyle(Color.white.opacity(0.08)))
                    }
            }

            HStack {
                Text(priceLabel)
                    .font(.system(size: 20, weight: .black, design: .rounded))
                    .foregroundStyle(priceTextColor)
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
                .stroke(isSelected ? selectedBorderColor : Color.white.opacity(0.08), lineWidth: isSelected ? 1.5 : 1)
        }
        .shadow(color: isSelected ? selectedShadowColor : Color.clear, radius: 24, y: 10)
    }

    @MainActor
    private func purchaseYearly() async {
        switch await entitlementManager.purchaseYearlyPro() {
        case .success:
            entitlementManager.dismissPaywall()
            dismiss()
        case .failure(let error):
            message = error.localizedDescription
        }
    }

    @MainActor
    private func purchaseLifetime() async {
        switch await entitlementManager.purchaseLifetimePro() {
        case .success:
            entitlementManager.dismissPaywall()
            dismiss()
        case .failure(let error):
            message = error.localizedDescription
        }
    }

    @MainActor
    private func restorePurchases() async {
        isRestoring = true
        defer { isRestoring = false }

        switch await entitlementManager.restorePurchases() {
        case .success:
            message = "Purchases restored."
            if entitlementManager.isProActive {
                entitlementManager.dismissPaywall()
                dismiss()
            }
        case .failure(let error):
            message = error.localizedDescription
        }
    }

    private var subscriptionDisclosureText: String {
        let yearlyPrice = entitlementManager.yearlyProduct?.displayPrice ?? "$10"
        let lifetimePrice = entitlementManager.lifetimeProduct?.displayPrice ?? "$30"
        return "GO Rider Pro Yearly is an auto-renewing subscription. Your Apple Account will be charged \(yearlyPrice) each year unless you cancel at least 24 hours before renewal. GO Rider Pro Lifetime is a one-time purchase for \(lifetimePrice). Payment is charged to your Apple Account. Manage or cancel subscriptions in Settings > Apple Account > Subscriptions."
    }

    private var paywallBackground: some ShapeStyle {
        if selectedPlan == .lifetime {
            return AnyShapeStyle(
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

        return AnyShapeStyle(Color.ink)
    }

    private var toolbarBackgroundColor: Color {
        selectedPlan == .lifetime ? lifetimeBackgroundTop : Color.ink
    }

    private var heroTitleColor: Color {
        selectedPlan == .lifetime ? Color(red: 1.0, green: 0.97, blue: 0.88) : .white
    }

    private var heroSubtitleColor: Color {
        selectedPlan == .lifetime ? Color(red: 0.98, green: 0.9, blue: 0.72) : .white.opacity(0.82)
    }

    private var sectionTitleColor: Color {
        selectedPlan == .lifetime ? Color(red: 1.0, green: 0.96, blue: 0.87) : .white
    }

    private var bodyTextColor: Color {
        selectedPlan == .lifetime ? Color(red: 0.96, green: 0.88, blue: 0.68) : .white.opacity(0.78)
    }

    private var benefitCardFill: Color {
        selectedPlan == .lifetime ? Color.black.opacity(0.22) : Color.black.opacity(0.2)
    }

    private var priceTextColor: Color {
        selectedPlan == .lifetime ? lifetimeHighlight : sectionTitleColor
    }

    private var restoreAccentColor: Color {
        selectedPlan == .lifetime ? Color(red: 1.0, green: 0.95, blue: 0.84) : .white
    }

    private var selectedBadgeFill: LinearGradient {
        LinearGradient(
            colors: selectedPlan == .lifetime ? [lifetimeHighlight, lifetimeAccent] : [Color.white, Color.white.opacity(0.84)],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private var selectedBadgeTextColor: Color {
        selectedPlan == .lifetime ? lifetimeBackgroundTop : Color.lime
    }

    private var selectedPlanCardFill: LinearGradient {
        LinearGradient(
            colors: selectedPlan == .lifetime
                ? [Color.white.opacity(0.12), lifetimeAccent.opacity(0.18)]
                : [Color.white.opacity(0.18), Color.white.opacity(0.08)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var unselectedPlanCardFill: Color {
        Color.black.opacity(selectedPlan == .lifetime ? 0.18 : 0.14)
    }

    private var selectedBorderColor: Color {
        selectedPlan == .lifetime ? lifetimeHighlight.opacity(0.9) : .white.opacity(0.72)
    }

    private var selectedIndicatorColor: Color {
        selectedPlan == .lifetime ? lifetimeHighlight : .white
    }

    private var selectedShadowColor: Color {
        selectedPlan == .lifetime ? lifetimeAccent.opacity(0.28) : Color.black.opacity(0.18)
    }

    private var lifetimeButtonFill: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.99, green: 0.88, blue: 0.54),
                Color(red: 0.94, green: 0.74, blue: 0.3)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var lifetimeBackgroundTop: Color {
        Color(red: 0.16, green: 0.09, blue: 0.03)
    }

    private var lifetimeBackgroundStart: Color {
        Color(red: 0.37, green: 0.2, blue: 0.06)
    }

    private var lifetimeBackgroundEnd: Color {
        Color(red: 0.63, green: 0.39, blue: 0.12)
    }

    private var lifetimeAccent: Color {
        Color(red: 0.84, green: 0.58, blue: 0.18)
    }

    private var lifetimeHighlight: Color {
        Color(red: 0.98, green: 0.84, blue: 0.49)
    }

    private var lifetimeButtonText: Color {
        Color(red: 0.23, green: 0.12, blue: 0.02)
    }
}
