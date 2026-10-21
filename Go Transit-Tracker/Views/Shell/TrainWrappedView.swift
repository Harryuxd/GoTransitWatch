//
//  TrainWrappedView.swift
//  Go Transit-Tracker
//
//  "Spotify Wrapped for trains" — a bold, story-style recap of the rider's year
//  on GO, built from `TransitHistoryStore.summary`. Opens as a full-screen shell
//  overlay above the tab bar.
//

import SwiftUI

struct TrainWrappedView: View {
    let year: Int
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @ObservedObject private var history = TransitHistoryStore.shared

    private var summary: TransitHistorySummary { history.summary(for: year) }
    private var yearString: String { String(year) }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color("WrappedDeepGreen"), Color("MapLocationGreen"), Color("BrandGreen")],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header

                    if summary.rideCount == 0 {
                        emptyState
                    } else {
                        heroStat(
                            value: "\(summary.rideCount)",
                            unit: summary.rideCount == 1 ? "ride" : "rides",
                            caption: "You rode GO \(summary.rideCount) times in \(yearString)."
                        )

                        statGrid

                        if let route = summary.mostRiddenRoute {
                            highlight(title: "Your top route", value: route, symbol: "arrow.triangle.swap")
                        }

                        highlight(
                            title: "Time on board",
                            value: durationText(summary.rideDuration),
                            symbol: "clock.fill"
                        )
                    }
                }
                .padding(24)
                .padding(.bottom, 40)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("YOUR YEAR IN TRANSIT")
                    .font(.system(size: 13, weight: .semibold))
                    .tracking(ShellTheme.sectionLabelTracking)
                    .foregroundStyle(.white.opacity(0.75))
                Text(verbatim: yearString)
                    .font(.system(size: 48, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
            Spacer()
            Button { navigation.clearOverlays() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.18), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close year in transit")
        }
    }

    private func heroStat(value: String, unit: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(value)
                    .font(.system(size: 80, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                Text(unit)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
            }
            Text(caption)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
        }
    }

    private var statGrid: some View {
        HStack(spacing: 14) {
            statCard(value: "\(Int(summary.distanceKilometres.rounded()))", unit: "km", label: "Distance")
            statCard(value: "\(summary.stationCount)", unit: "", label: "Stations")
            statCard(value: "\(summary.lineCount)", unit: "", label: "Lines")
        }
    }

    private func statCard(value: String, unit: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func highlight(title: String, value: String, symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(.white.opacity(0.16), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                Text(value)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "Your \(yearString) recap is waiting")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
            Text("Track trains and complete rides to build your year in transit. Every trip adds to your distance, stations, and lines.")
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.85))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func durationText(_ interval: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute]
        formatter.unitsStyle = .abbreviated
        return formatter.string(from: interval) ?? "0m"
    }
}
