//
//  AppIntentSnippetViews.swift
//  Go Transit-Tracker
//
//  SwiftUI cards displayed inside Siri and Shortcuts when running App Intents.
//

import SwiftUI

struct TripDepartureSnippetView: View {
    let fromName: String
    let toName: String
    let items: [GOAssistantDepartureItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header: From -> To
            HStack(spacing: 6) {
                Text(fromName)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(toName)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Spacer()
            }
            .foregroundStyle(.primary)

            if items.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "moon.stars.fill")
                        .foregroundStyle(.secondary)
                    Text("No upcoming departures found right now.")
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            } else {
                VStack(spacing: 8) {
                    ForEach(items.prefix(3)) { item in
                        HStack(spacing: 10) {
                            // Line color strip
                            RoundedRectangle(cornerRadius: 2)
                                .fill(GOLine.find(code: item.lineCode)?.displayColor ?? Color.green)
                                .frame(width: 4, height: 34)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.time)
                                        .font(.system(size: 16, weight: .bold, design: .rounded))
                                    // Only show the terminus when it adds info beyond the header route.
                                    if shouldShowDestination(item.destination) {
                                        Text("to \(item.destination)")
                                            .font(.system(size: 13, weight: .medium, design: .rounded))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                HStack(spacing: 6) {
                                    Text(item.lineName)
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .foregroundStyle(.secondary)
                                    if let platform = item.platform, !platform.isEmpty, platform != "-" {
                                        Text("• Plat \(platform)")
                                            .font(.system(size: 11, weight: .bold, design: .rounded))
                                            .foregroundStyle(Color.lime)
                                    }
                                }
                            }

                            Spacer()

                            if !item.status.isEmpty {
                                Text(item.status)
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(item.isDelayed ? Color.red.opacity(0.18) : Color.green.opacity(0.18))
                                    .foregroundStyle(item.isDelayed ? Color.red : Color.green)
                                    .clipShape(Capsule())
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .padding(14)
        .background(Color(UIColor.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// Hide the per-row terminus when it just repeats the header destination.
    private func shouldShowDestination(_ destination: String) -> Bool {
        let dest = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dest.isEmpty, dest != "—", dest != "--" else { return false }
        let to = toName.trimmingCharacters(in: .whitespacesAndNewlines)
        if to.isEmpty { return true }
        return !dest.localizedCaseInsensitiveContains(to)
            && !to.localizedCaseInsensitiveContains(dest)
    }
}

struct LineAlertSnippetView: View {
    let lineName: String
    let lineCode: String?
    let alerts: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if let lineCode, let line = GOLine.find(code: lineCode) {
                    Circle()
                        .fill(line.displayColor)
                        .frame(width: 10, height: 10)
                }
                Text("\(lineName) Alerts")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Spacer()
                Image(systemName: alerts.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(alerts.isEmpty ? Color.green : Color.orange)
            }

            if alerts.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.green)
                    Text("All systems normal. No active service advisories.")
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(alerts.prefix(3), id: \.self) { alert in
                        HStack(alignment: .top, spacing: 6) {
                            Text("•")
                                .foregroundStyle(.secondary)
                            Text(alert)
                                .font(.system(size: 13, design: .rounded))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(Color(UIColor.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct PlatformSnippetView: View {
    let destinationName: String
    let atStationName: String
    let platform: String?
    let departureTime: String?
    let lineName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Train to \(destinationName)")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                    if let departureTime {
                        Text("Departs \(departureTime) from \(atStationName)")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let lineName {
                    Text(lineName)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 12) {
                if let platform, !platform.isEmpty, platform != "-" {
                    HStack(spacing: 6) {
                        Image(systemName: "tram.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(Color.lime)
                        Text("Platform \(platform)")
                            .font(.system(size: 20, weight: .black, design: .rounded))
                            .foregroundStyle(.primary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.lime.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.badge.questionmark")
                            .font(.system(size: 14))
                            .foregroundStyle(.orange)
                        Text("Platform Pending (usually posted 10m before)")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.orange.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
        .padding(14)
        .background(Color(UIColor.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
