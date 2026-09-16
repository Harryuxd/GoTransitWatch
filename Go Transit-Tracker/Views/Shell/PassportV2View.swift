//
//  PassportV2View.swift
//  Go Transit-Tracker
//
//  Flighty "Passport" tab for the V2 shell: a lifetime / yearly stats passport
//  card plus the Year in Transit (Wrapped) entry. Scope toggles between All-Time
//  and the current year. Stats come from the durable `TransitHistoryStore`.
//

import SwiftUI
import Combine

struct PassportV2View: View {
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @ObservedObject private var history = TransitHistoryStore.shared
    @Environment(\.shellBottomInset) private var bottomInset
    @Environment(\.openURL) private var openURL

    @State private var scope: Scope = .allTime
    @State private var showAlerts = false

    private enum Scope: Hashable { case allTime, year }

    private var currentYear: Int { Calendar.current.component(.year, from: Date()) }

    private var summary: TransitHistorySummary {
        switch scope {
        case .allTime: return TransitHistorySummary(trips: history.completedTrips)
        case .year:    return history.summary(for: currentYear)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if !entitlementManager.isProActive { proBanner }
                passportCard
                if summary.distanceKilometres > 0 { ecoCard }
                yearInTransitCard
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.top, 14)
            .padding(.bottom, bottomInset + 24)
        }
        .scrollIndicators(.hidden)
        .shellPinnedHeader {
            VStack(spacing: 0) {
                ShellSheetHeader(title: "Passport", onAlerts: { showAlerts = true }, showsBottomFade: false)
                scopePicker
                Color.clear.frame(height: ShellTheme.sheetHeaderFadeHeight)
            }
            .background {
                ShellSheetChromeFadeBackground()
                    .ignoresSafeArea(edges: .top)
            }
        }
        .background(ShellTheme.sheetBackground)
        .sheet(isPresented: $showAlerts) {
            ShellAlertsView()
                .presentationDragIndicator(.hidden)
                .presentationBackground(ShellTheme.sheetBackground)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
        }
        .sheet(item: $entitlementManager.presentedPaywallSource) { source in
            ProPaywallView(source: source)
                .fontDesign(.rounded)
                .presentationDetents([.fraction(0.95)])
                .environmentObject(entitlementManager)
        }
    }

    // MARK: - Scope picker (All-Time / current year)

    private var scopePicker: some View {
        HStack(spacing: 8) {
            scopeChip(title: "All-Time", isSelected: scope == .allTime) { scope = .allTime }
            scopeChip(title: "\(currentYear)", isSelected: scope == .year) { scope = .year }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.bottom, 8)
        .background(ShellTheme.sheetBackground)
    }

    private func scopeChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isSelected ? ShellTheme.primaryText : ShellTheme.tertiaryText)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background {
                    if isSelected {
                        Capsule().fill(ShellTheme.cardBackground)
                        Capsule().stroke(ShellTheme.cardBorder, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Pro banner

    private var proBanner: some View {
        Button {
            entitlementManager.presentPaywall(source: .homeUpsell)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("PRO")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(ShellTheme.accent)
                        Text("Complete Your Map & Stats")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ShellTheme.primaryText)
                    }
                    Text("Upgrade to keep a full lifetime history of every ride.")
                        .font(.system(size: 12))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
            }
            .padding(16)
            .background(ShellTheme.accentSoft, in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                    .stroke(ShellTheme.accent.opacity(0.25), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Passport stat card

    private var passportCard: some View {
        let scopeTitle = scope == .allTime ? "ALL-TIME GO PASSPORT" : "\(currentYear) GO PASSPORT"
        return VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(scopeTitle)
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(.white)
                    Text("PASSPORT · PASS · PASAPORTE")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(ShellTheme.sectionLabelTracking)
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                Image(systemName: "wallet.pass.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }

            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 24) {
                    passportStat("RIDES", primaryValue("\(summary.rideCount)"), subtitle: summary.rideCount == 1 ? "1 trip" : nil)
                    passportStat("DISTANCE", primaryValue("\(Int(summary.distanceKilometres.rounded()))"), unit: "km", subtitle: aroundWorld)
                }
                HStack(alignment: .top, spacing: 24) {
                    passportStat("TIME ON TRAIN", durationValue)
                    passportStat("STATIONS", primaryValue("\(summary.stationCount)"))
                    passportStat("LINES", primaryValue("\(summary.lineCount)"))
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { geometry in
                Image("PassportCardBackground")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .bottom)
                    .clipped()
                    .overlay(Color.black.opacity(0.25))
                    .accessibilityHidden(true)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(scopeTitle), \(summary.rideCount) rides, \(Int(summary.distanceKilometres.rounded())) kilometres")
    }

    private func passportStat(_ label: String, _ value: (String, String), unit: String = "", subtitle: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .tracking(ShellTheme.sectionLabelTracking)
                .foregroundStyle(.white.opacity(0.6))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value.0)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
    }

    private func primaryValue(_ value: String) -> (String, String) { (value, "") }

    private var durationValue: (String, String) {
        let totalMinutes = max(0, Int(summary.rideDuration / 60))
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours > 0 { return ("\(hours)h \(mins)m", "") }
        return ("\(mins)m", "")
    }

    private var aroundWorld: String? {
        let laps = summary.distanceKilometres / 40_075
        guard laps > 0 else { return nil }
        return String(format: "%.1fx around the world", laps)
    }

    // MARK: - Eco impact (transit vs driving)

    private static let metrolinxEcoURL = URL(string: "https://www.metrolinx.com/en/news/transit-for-cleaner-air")!

    /// CO₂ avoided by riding instead of driving. Per Metrolinx, a GO Train trip
    /// cuts your GHG emissions ~90% vs driving the same distance, so we apply a
    /// 90% reduction to an average car factor (~0.192 kg CO₂/km).
    private var co2SavedKilograms: Double {
        max(0, summary.distanceKilometres * 0.192 * 0.90)
    }

    /// Rough litres of gasoline not burned (~8.8 L / 100 km car average).
    private var gasSavedLitres: Double {
        summary.distanceKilometres * 0.088
    }

    private var ecoCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                Text("Eco Impact")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 24) {
                ecoStat("CO₂ AVOIDED", value: formattedMass(co2SavedKilograms))
                ecoStat("GAS NOT BURNED", value: "\(Int(gasSavedLitres.rounded())) L")
            }

            Text("Riding GO instead of driving the same distance cuts your greenhouse-gas emissions by about 90%.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)

            Button {
                openURL(Self.metrolinxEcoURL)
            } label: {
                HStack(spacing: 4) {
                    Text("Source: Metrolinx")
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .bold))
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Color(hex: "#0C7A3C"), Color(hex: "#0A5A2C")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Eco impact. \(formattedMass(co2SavedKilograms)) of CO2 avoided, \(Int(gasSavedLitres.rounded())) litres of gas not burned, per Metrolinx.")
    }

    private func ecoStat(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            Text(value)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(.white)
        }
    }

    private func formattedMass(_ kilograms: Double) -> String {
        if kilograms >= 1000 {
            return String(format: "%.1f t", kilograms / 1000)
        }
        return "\(Int(kilograms.rounded())) kg"
    }

    // MARK: - Year in Transit

    private var yearInTransitCard: some View {
        Button {
            navigation.presentWrapped(year: currentYear)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "sparkles")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(ShellTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Year in Transit")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                    Text("Your \(currentYear) GO recap, story-style")
                        .font(.system(size: 12))
                        .foregroundStyle(ShellTheme.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
            }
            .padding(16)
            .background(ShellTheme.cardBackground, in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                    .stroke(ShellTheme.cardBorder, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }
}
