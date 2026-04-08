import SwiftUI
import Combine

// MARK: - Trip Detail View
struct TripDetailView: View {
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var viewModel: TripDetailViewModel
    @State private var now = Date()
    let departure: Departure

    init(departure: Departure) {
        self.departure = departure
        _viewModel = StateObject(wrappedValue: TripDetailViewModel(departure: departure))
    }

    var lineColor: Color {
        Color(hex: GOLine.find(code: departure.lineCode)?.color ?? "#00853F")
    }

    var stopTimeline: [(name: String, time: String, date: Date, passed: Bool)] {
        viewModel.stops.map {
            (
                name: $0.name,
                time: $0.time.formattedTransitTime(using: settings.timeFormat),
                date: $0.time,
                passed: $0.time <= now
            )
        }
    }

    private var lastPassedStopIndex: Int? {
        stopTimeline.lastIndex(where: { $0.date <= now })
    }

    private var approachingStopIndex: Int? {
        guard let lastPassedStopIndex else { return stopTimeline.isEmpty ? nil : 0 }
        let nextIndex = lastPassedStopIndex + 1
        return nextIndex < stopTimeline.count ? nextIndex : nil
    }

    var originName: String {
        stopTimeline.first?.name ?? "Origin"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                // Hero card
                TripHeroCard(departure: departure, lineColor: lineColor, originName: originName)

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

                    if viewModel.isLoading && stopTimeline.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                                .tint(Color("GOGreen"))
                            Text("Loading trip stops…")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.secondary)
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 12)
                    } else if let error = viewModel.error, stopTimeline.isEmpty {
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 12)
                    } else {
                        ForEach(Array(stopTimeline.enumerated()), id: \.offset) { idx, stop in
                            StopTimelineRow(
                                name:     stop.name,
                                time:     stop.time,
                                passed:   stop.passed,
                                isApproaching: idx == approachingStopIndex && !stop.passed,
                                topSegmentActive: idx > 0 && isSegmentActive(leadingIndex: idx - 1),
                                bottomSegmentActive: idx < stopTimeline.count - 1 && isSegmentActive(leadingIndex: idx),
                                lineColor: lineColor,
                                isFirst:  idx == 0,
                                isLast:   idx == stopTimeline.count - 1
                            )
                        }
                    }
                }
                .padding(.bottom, 32)
            }
        }
        .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("Trip #\(departure.tripNumber ?? "")")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.loadTripStops() }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { value in
            now = value
        }
    }

    private func isSegmentActive(leadingIndex: Int) -> Bool {
        guard let lastPassedStopIndex else { return false }
        return leadingIndex <= lastPassedStopIndex
    }
}

// MARK: - Trip Hero Card
struct TripHeroCard: View {
    @EnvironmentObject private var settings: AppSettings
    let departure: Departure
    let lineColor:  Color
    var originName: String = "Origin"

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
                    Text(originName.uppercased())
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)
                    Text((departure.scheduledDepartureTime ?? "–").formattedTransitTime(using: settings.timeFormat))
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
    let isApproaching: Bool
    let topSegmentActive: Bool
    let bottomSegmentActive: Bool
    let lineColor: Color
    let isFirst:   Bool
    let isLast:    Bool
    @State private var isPulsing = false

    private var isEndpoint: Bool { isFirst || isLast }
    private var indicatorColor: Color { Color("GOGreen") }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            // Timeline column
            VStack(spacing: 0) {
                ZStack {
                    Rectangle()
                        .fill(isFirst ? Color.clear : lineColor.opacity(0.2))
                        .frame(width: 2, height: 20)

                    Rectangle()
                        .fill(isFirst ? Color.clear : lineColor.opacity(topSegmentActive ? 1 : 0))
                        .frame(width: 2, height: 20)
                }

                Circle()
                    .fill(passed || isFirst ? indicatorColor : Color.clear)
                    .frame(width: isEndpoint ? 14 : 10, height: isEndpoint ? 14 : 10)
                    .overlay(
                        Circle().stroke(indicatorColor, lineWidth: 2)
                    )
                    .scaleEffect(isApproaching ? (isPulsing ? 1.18 : 1.0) : 1)
                    .shadow(color: isApproaching ? indicatorColor.opacity(isPulsing ? 0.45 : 0.18) : .clear, radius: isApproaching ? 8 : 0)

                ZStack {
                    Rectangle()
                        .fill(isLast ? Color.clear : lineColor.opacity(0.2))
                        .frame(width: 2)
                        .frame(minHeight: 24)

                    Rectangle()
                        .fill(isLast ? Color.clear : lineColor.opacity(bottomSegmentActive ? 1 : 0))
                        .frame(width: 2)
                        .frame(minHeight: 24)
                }
            }
            .frame(width: 50)

            // Stop info
            HStack {
                Text(name)
                    .font(.system(size: isFirst || isLast ? 15 : 14,
                                  weight: isFirst || isLast ? .semibold : .regular))
                    .foregroundColor(passed ? .primary : (isApproaching ? indicatorColor : .secondary))
                Spacer()
                Text(time)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundColor(passed ? lineColor : (isApproaching ? indicatorColor : .secondary))
            }
            .padding(.trailing, 20)
            .padding(.top, 8)
            .padding(.bottom, 8)
        }
        .padding(.leading, 20)
        .onAppear {
            guard isApproaching else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }
}
