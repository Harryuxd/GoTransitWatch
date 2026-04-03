import SwiftUI

// MARK: - Trip Detail View
struct TripDetailView: View {
    let departure: Departure

    var lineColor: Color {
        Color(hex: GOLine.find(code: departure.lineCode)?.color ?? "#00853F")
    }

    // Mock stop timeline for the trip
    var stopTimeline: [(name: String, time: String, passed: Bool)] {
        [
            ("Union Station",   departure.scheduledDepartureTime ?? "08:00", true),
            ("Exhibition GO",   minutesAfter(departure.scheduledDepartureTime, 8),  true),
            ("Mimico GO",       minutesAfter(departure.scheduledDepartureTime, 14), false),
            ("Long Branch GO",  minutesAfter(departure.scheduledDepartureTime, 22), false),
            ("Port Credit GO",  minutesAfter(departure.scheduledDepartureTime, 31), false),
            ("Clarkson GO",     minutesAfter(departure.scheduledDepartureTime, 39), false),
            ("Oakville GO",     minutesAfter(departure.scheduledDepartureTime, 47), false),
            ("Bronte GO",       minutesAfter(departure.scheduledDepartureTime, 55), false),
            ("Appleby GO",      minutesAfter(departure.scheduledDepartureTime, 62), false),
            (departure.destinationName ?? "Terminal", minutesAfter(departure.scheduledDepartureTime, 72), false),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                // Hero card
                TripHeroCard(departure: departure, lineColor: lineColor)

                // Stats row
                TripStatsRow(departure: departure, lineColor: lineColor)
                    .padding(.top, 16)
                    .padding(.horizontal, 16)

                // Stop timeline
                VStack(alignment: .leading, spacing: 0) {
                    Text("STOPS")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 20)
                        .padding(.top, 24)
                        .padding(.bottom, 12)

                    ForEach(Array(stopTimeline.enumerated()), id: \.offset) { idx, stop in
                        StopTimelineRow(
                            name:     stop.name,
                            time:     stop.time,
                            passed:   stop.passed,
                            lineColor: lineColor,
                            isFirst:  idx == 0,
                            isLast:   idx == stopTimeline.count - 1
                        )
                    }
                }
                .padding(.bottom, 32)
            }
        }
        .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("Trip #\(departure.tripNumber ?? "")")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func minutesAfter(_ base: String?, _ mins: Int) -> String {
        guard let base = base else { return "–" }
        let parts = base.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return "–" }
        let total = parts[0] * 60 + parts[1] + mins
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

// MARK: - Trip Hero Card
struct TripHeroCard: View {
    let departure: Departure
    let lineColor:  Color

    var statusColor: Color { departure.departureStatus.color }

    var body: some View {
        VStack(spacing: 0) {
            // Top: line stripe
            HStack {
                HStack(spacing: 8) {
                    Text(departure.lineCode ?? "")
                        .font(.system(size: 13, weight: .black, design: .monospaced))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(lineColor)
                        .cornerRadius(6)
                    Text(departure.lineName ?? "")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.primary)
                }
                Spacer()
                StatusBadge(status: departure.departureStatus)
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 14)

            Divider().padding(.horizontal, 20)

            // Route row
            HStack(alignment: .center, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("UNION STATION")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)
                    Text(departure.scheduledDepartureTime ?? "–")
                        .font(.system(size: 28, weight: .black, design: .monospaced))
                        .foregroundColor(.primary)
                }

                Spacer()

                VStack(spacing: 4) {
                    Image(systemName: "train.side.front.car")
                        .font(.system(size: 22))
                        .foregroundColor(lineColor)
                    Rectangle()
                        .fill(lineColor)
                        .frame(height: 2)
                }
                .frame(maxWidth: 80)

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("DESTINATION")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)
                    Text(departure.destinationName ?? "")
                        .font(.system(size: 20, weight: .black))
                        .foregroundColor(.primary)
                        .multilineTextAlignment(.trailing)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
        }
        .background(Color(UIColor.systemBackground))
    }
}

// MARK: - Stats Row
struct TripStatsRow: View {
    let departure: Departure
    let lineColor:  Color

    var body: some View {
        HStack(spacing: 12) {
            StatCard(icon: "signpost.right.fill",
                     label: "Platform",
                     value: departure.platform ?? "TBA",
                     color: lineColor)

            StatCard(icon: "arrow.triangle.turn.up.right.circle.fill",
                     label: "Direction",
                     value: departure.direction ?? "–",
                     color: .blue)

            StatCard(icon: "number.circle.fill",
                     label: "Trip No.",
                     value: departure.tripNumber ?? "–",
                     color: .purple)
        }
    }
}

struct StatCard: View {
    let icon:  String
    let label: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundColor(color)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundColor(.primary)
            Text(label.uppercased())
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color(UIColor.systemBackground))
        .cornerRadius(14)
    }
}

// MARK: - Stop Timeline Row
struct StopTimelineRow: View {
    let name:      String
    let time:      String
    let passed:    Bool
    let lineColor: Color
    let isFirst:   Bool
    let isLast:    Bool

    var dotColor: Color { passed ? lineColor : Color(UIColor.systemGray4) }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            // Timeline column
            VStack(spacing: 0) {
                Rectangle()
                    .fill(isFirst ? Color.clear : lineColor.opacity(passed ? 1 : 0.2))
                    .frame(width: 2, height: 20)

                Circle()
                    .fill(dotColor)
                    .frame(width: isFirst || isLast ? 14 : 10, height: isFirst || isLast ? 14 : 10)
                    .overlay(
                        Circle().stroke(lineColor, lineWidth: isFirst || isLast ? 2 : 0)
                    )

                Rectangle()
                    .fill(isLast ? Color.clear : lineColor.opacity(passed ? 1 : 0.2))
                    .frame(width: 2)
                    .frame(minHeight: 24)
            }
            .frame(width: 50)

            // Stop info
            HStack {
                Text(name)
                    .font(.system(size: isFirst || isLast ? 15 : 14,
                                  weight: isFirst || isLast ? .semibold : .regular))
                    .foregroundColor(passed ? .primary : .secondary)
                Spacer()
                Text(time)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundColor(passed ? lineColor : .secondary)
            }
            .padding(.trailing, 20)
            .padding(.top, 8)
            .padding(.bottom, 8)
        }
        .padding(.leading, 20)
    }
}
