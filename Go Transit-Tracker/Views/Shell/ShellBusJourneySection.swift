import SwiftUI

/// Itinerary cards pair each scheduled departure choice with its ride and transfer.
struct ShellBusJourneySection: View {
    let legs: [GoViewModel.JourneyLeg]
    var firstBoardingPlatform: String? = nil
    let trip: GoViewModel.GoTrip
    var resumedSelection: JourneyDepartureSelection? = nil
    var onSelectDeparture: ((JourneyDepartureSelection) -> Void)? = nil
    var onSelectStop: ((String) -> Void)? = nil
    var refreshPlatforms = true
    var firstLegPlatformAccess: Bool? = nil
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.scenePhase) private var scenePhase
    @State private var boardingPlatforms: [String: String] = [:]
    @State private var expandedLegIDs: Set<String> = []
    @ScaledMetric(relativeTo: .body) private var stopMarkerRowHeight: CGFloat = 22
    @ScaledMetric(relativeTo: .body) private var stopSpacing: CGFloat = 17

    private let rideCardInset: CGFloat = 16
    private let stopPanelInset: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(legs.enumerated()), id: \.element.id) { index, leg in
                VStack(alignment: .leading, spacing: 10) {
                    if let onSelectDeparture {
                        ShellJourneyDeparturePicker(legs: legs, index: index, currentTrip: trip,
                                                    resumedSelection: resumedSelection?.index == index ? resumedSelection : nil,
                                                    onSelect: onSelectDeparture)
                    }
                    legRow(leg)
                }
                .id("journey-leg-\(index)")
                if index < legs.count - 1 {
                    connection(after: leg, before: legs[index + 1])
                        .padding(.leading, rideCardInset + stopPanelInset)
                        .padding(.trailing, rideCardInset)
                        .padding(.vertical, 18)
                }
            }
        }
        .task(id: PlatformRefreshID(legs: legs, enabled: shouldRefreshPlatforms)) {
            boardingPlatforms = [:]
            guard shouldRefreshPlatforms else { return }
            while !Task.isCancelled {
                let platforms = await JourneyBoardingPlatforms.load(legs: legs)
                guard !Task.isCancelled else { return }
                boardingPlatforms = platforms
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
            }
        }
    }

    private struct PlatformRefreshID: Hashable {
        let legs: [GoViewModel.JourneyLeg]
        let enabled: Bool
    }

    private var shouldRefreshPlatforms: Bool {
        refreshPlatforms && scenePhase == .active && entitlementManager.hasAccess(to: .platformNumbers)
    }

    private func legRow(_ leg: GoViewModel.JourneyLeg) -> some View {
        let expanded = expandedLegIDs.contains(leg.id)
        let destination = leg.alightStopName ?? leg.alightStopCode
        let hasPlatformAccess = (leg.id == legs.first?.id ? firstLegPlatformAccess : nil)
            ?? entitlementManager.hasAccess(to: .platformNumbers)
        let rawPlatform = ProFeatureGate.platformChipRawText(
            platform: boardingPlatforms[leg.id] ?? (leg.id == legs.first?.id ? firstBoardingPlatform : nil),
            likelyPlatform: nil, hasPlatformAccess: hasPlatformAccess
        )
        let platform = leg.mode == .bus
            ? ShellPlatformChip.busChipText(rawPlatform, stopCode: leg.boardStopCode) : rawPlatform
        return VStack(alignment: .leading, spacing: 14) {
            if leg.mode == .bus {
                JourneyBusRouteBadge(number: leg.lineCode ?? "GO", size: 44)
            } else {
                Label {
                    Text([leg.lineCode, GOLine.find(code: leg.lineCode)?.name]
                        .compactMap { $0 }.joined(separator: " · ").ifEmpty("GO"))
                } icon: {
                    JourneyGOLogo(height: 18)
                        .foregroundStyle(.white)
                }
                .font(.headline.weight(.heavy))
            }
            if let destination {
                Text("Toward \(GOStation.compactGlanceStationName(destination))")
                    .font(.title2.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: stopSpacing) {
                stopRow(leg.boardStopName ?? leg.boardStopCode ?? String(localized: "Board here"),
                        code: leg.boardStopCode, date: leg.departDate, isEndpoint: true,
                        platform: platform, isBus: leg.mode == .bus)
                if expanded {
                    Button {
                        expandedLegIDs.remove(leg.id)
                    } label: {
                        VStack(alignment: .leading, spacing: stopSpacing) {
                            ForEach(Array(leg.intermediateStops.enumerated()), id: \.offset) { _, stop in
                                stopRow(stop.name, code: nil, date: stop.time, isEndpoint: false)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Hide stops"))
                } else if !leg.intermediateStops.isEmpty {
                    Button {
                        expandedLegIDs.insert(leg.id)
                    } label: {
                        Label(PassengerStopCount.label(leg.intermediateStops.count), systemImage: "chevron.down")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                            .padding(.leading, ShellStopRail.columnWidth + ShellStopRail.labelSpacing)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Show stops"))
                }
                stopRow(destination ?? String(localized: "Exit here"),
                        code: leg.alightStopCode, date: leg.arriveDate, isEndpoint: true)
            }
            .backgroundPreferenceValue(StopEndpoints.self) { endpoints in
                GeometryReader { geometry in
                    if let first = endpoints.first, let last = endpoints.last, endpoints.count == 2 {
                        let start = geometry[first]
                        let end = geometry[last]
                        ShellStopRail(fill: AnyShapeStyle(Color.white.opacity(0.20)),
                                      height: abs(end.y - start.y) + 2 * ShellStopRail.endInset)
                            .position(x: start.x, y: (start.y + end.y) / 2)
                    }
                }
                .accessibilityHidden(true)
            }
            .padding(.horizontal, stopPanelInset)
            .padding(.vertical, 14)
            .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .foregroundStyle(.white)
        .padding(rideCardInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(journeyPanelColor(for: leg), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func stopRow(_ name: String, code: String?, date: Date?, isEndpoint: Bool,
                         platform: String? = nil, isBus: Bool = false) -> some View {
        let nameAndTime = HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if date != nil || (platform != nil && platform != "--") {
                VStack(alignment: .trailing, spacing: 6) {
                    if let date {
                        Text(date.formattedTransitTime(using: settings.timeFormat))
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let platform, platform != "--" {
                        ShellPlatformChip(platformText: platform, isBus: isBus, style: .onRoute, large: true)
                    }
                }
                .layoutPriority(1)
            }
        }
        .font(isEndpoint ? .body.weight(.semibold) : .subheadline)
        return HStack(alignment: .top, spacing: ShellStopRail.labelSpacing) {
            ZStack {
                Circle()
                    .fill(.white)
                    .frame(width: ShellStopRail.dotDiameter, height: ShellStopRail.dotDiameter)
                    .anchorPreference(key: StopEndpoints.self, value: .center) { isEndpoint ? [$0] : [] }
            }
            .frame(width: ShellStopRail.columnWidth, height: stopMarkerRowHeight)
            .accessibilityHidden(true)
            if let code, let onSelectStop, GOStation.station(forStopCode: code) != nil {
                Button { onSelectStop(code) } label: { nameAndTime.frame(minHeight: 44, alignment: .leading) }
                    .buttonStyle(.plain)
            } else {
                nameAndTime.accessibilityElement(children: .combine)
            }
        }
    }

    private struct StopEndpoints: PreferenceKey {
        static var defaultValue: [Anchor<CGPoint>] { [] }

        static func reduce(value: inout [Anchor<CGPoint>], nextValue: () -> [Anchor<CGPoint>]) {
            value.append(contentsOf: nextValue())
        }
    }

    private func connection(after previous: GoViewModel.JourneyLeg, before next: GoViewModel.JourneyLeg) -> some View {
        let sameStop = previous.alightStopCode == next.boardStopCode
        let minutes = max(0, Int((next.departDate ?? .distantPast).timeIntervalSince(previous.arriveDate ?? .distantFuture) / 60))
        return HStack(spacing: ShellStopRail.labelSpacing) {
            VStack(spacing: 6) {
                ForEach(0..<4) { _ in Circle().fill(journeyPanelColor(for: next).opacity(0.6)).frame(width: 5, height: 5) }
            }
            .frame(width: ShellStopRail.columnWidth)
            .accessibilityHidden(true)
            // A walk gets an icon; the title and its wait time share one left edge.
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if !sameStop {
                    Image(systemName: "figure.walk")
                        .font(.subheadline.weight(.medium))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(sameStop ? "Transfer at \(GOStation.compactGlanceStationName(next.boardStopName ?? "this stop"))" : "Walk to \(GOStation.compactGlanceStationName(next.boardStopName ?? "the next stop"))")
                        .font(.subheadline.weight(.medium))
                    if minutes > 0 {
                        let waitLabel = AppTheme.durationLabel(minutes: minutes)
                        Text(sameStop ? "\(waitLabel) wait" : "\(waitLabel) connection time")
                            .font(.footnote)
                    }
                }
            }
            .foregroundStyle(ShellTheme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

}

/// Matches the current itinerary: departure choices above a rounded ride/stop card.
/// Neutral placeholders reserve space without presenting guessed service information.
extension ShellBusJourneySection {
    struct Skeleton: View {
        var legCount: Int = 1
        var showsDeparturePicker = true
        @ScaledMetric(relativeTo: .body) private var stopSpacing: CGFloat = 17

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(0..<legCount, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 10) {
                        if showsDeparturePicker {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(0..<3, id: \.self) { _ in
                                        ShellJourneyDeparturePicker.SkeletonTile()
                                    }
                                }
                            }
                            .disabled(true)
                        }
                        rideCard
                        if index < legCount - 1 {
                            HStack(spacing: ShellStopRail.labelSpacing) {
                                ShellSkeleton.capsule(width: ShellStopRail.columnWidth, height: 38)
                                VStack(alignment: .leading, spacing: 6) {
                                    ShellSkeleton.block(width: 160, height: 14)
                                    ShellSkeleton.block(width: 92, height: 12)
                                }
                            }
                            .padding(.horizontal, 28)
                            .padding(.vertical, 18)
                        }
                    }
                }
            }
            .shimmering()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Loading stops"))
        }

        private var rideCard: some View {
            VStack(alignment: .leading, spacing: 14) {
                ShellSkeleton.capsule(width: 112, height: 22)
                ShellSkeleton.block(width: 190, height: 28, cornerRadius: 7)
                VStack(alignment: .leading, spacing: stopSpacing) {
                    // No gate placeholder: most bus stops are curbside with none.
                    endpoint
                    ShellSkeleton.block(width: 84, height: 14)
                        .frame(height: 44)
                        .padding(.leading, ShellStopRail.columnWidth + ShellStopRail.labelSpacing)
                    endpoint
                }
                .background(alignment: .leading) {
                    GeometryReader { geometry in
                        ShellStopRail(fill: AnyShapeStyle(ShellTheme.fieldBackground.opacity(0.6)),
                                      height: max(0, geometry.size.height - 22))
                            .frame(width: ShellStopRail.columnWidth)
                    }
                    .accessibilityHidden(true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 14)
                .background(ShellTheme.fieldBackground.opacity(0.5),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ShellTheme.cardBackground,
                        in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(ShellTheme.cardBorder)
            }
        }

        private var endpoint: some View {
            HStack(alignment: .top, spacing: ShellStopRail.labelSpacing) {
                Circle().fill(ShellTheme.fieldBackground)
                    .frame(width: ShellStopRail.dotDiameter, height: ShellStopRail.dotDiameter)
                    .frame(width: ShellStopRail.columnWidth, height: 22)
                HStack {
                    ShellSkeleton.block(height: 18)
                    Spacer(minLength: 16)
                    ShellSkeleton.block(width: 44, height: 18)
                }
            }
            .frame(minHeight: 44, alignment: .topLeading)
        }
    }
}
