import SwiftUI

struct JourneyDepartureSelection {
    let index: Int
    let trip: GoViewModel.GoTrip
    let options: [JourneyDepartureOptions.Option]
    let horizontalOffset: CGFloat
}

struct ShellJourneyDeparturePicker: View {
    static let cornerRadius: CGFloat = 26
    static let minimumTileHeight: CGFloat = 152
    let legs: [GoViewModel.JourneyLeg]
    let index: Int
    let currentTrip: GoViewModel.GoTrip
    let resumedSelection: JourneyDepartureSelection?
    let onSelect: (JourneyDepartureSelection) -> Void
    @EnvironmentObject private var settings: AppSettings
    @State private var options: [JourneyDepartureOptions.Option] = []
    @State private var isLoading = true
    @State private var failed = false
    @State private var retry = 0
    @State private var scrollPosition = ScrollPosition()
    @State private var horizontalOffset: CGFloat = 0

    private var selected: GoViewModel.JourneyLeg { legs[index] }
    @ScaledMetric(relativeTo: .body) private var tileWidth = 124.0
    @ScaledMetric(relativeTo: .title) private var numeralSize = 40.0

    init(legs: [GoViewModel.JourneyLeg], index: Int, currentTrip: GoViewModel.GoTrip,
         resumedSelection: JourneyDepartureSelection?, onSelect: @escaping (JourneyDepartureSelection) -> Void) {
        self.legs = legs
        self.index = index
        self.currentTrip = currentTrip
        self.resumedSelection = resumedSelection
        self.onSelect = onSelect
        _options = State(initialValue: resumedSelection?.options ?? [])
        _isLoading = State(initialValue: resumedSelection == nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TimelineView(.periodic(from: .now, by: 15)) { clock in
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        DepartureTileRow(spacing: 10) {
                            ForEach(displayOptions) { option in
                                departure(option.leg, trip: option.trip, now: clock.date,
                                          isSelected: option.leg.id == selected.id && option.leg.departDate == selected.departDate)
                                    .id(option.id)
                            }
                            if isLoading && options.isEmpty {
                                ForEach(0..<2, id: \.self) { _ in
                                    SkeletonTile()
                                        .shimmering()
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition($scrollPosition)
                    .onScrollGeometryChange(for: CGFloat.self) {
                        max(0, $0.contentOffset.x + $0.contentInsets.leading)
                    } action: { _, offset in
                        horizontalOffset = offset
                    }
                    .task {
                        if let resumedSelection {
                            scrollPosition.scrollTo(x: resumedSelection.horizontalOffset)
                        }
                    }
                    .onChange(of: options.count) {
                        guard resumedSelection == nil else { return }
                        let current = JourneyDepartureOptions.Option(leg: selected, trip: nil)
                        proxy.scrollTo(current.id, anchor: .leading)
                    }
                }
            }
            if failed {
                Button { retry += 1 } label: {
                    Label(String(localized: "Retry", comment: "Try loading data again"), systemImage: "arrow.clockwise")
                }
                .font(.footnote.weight(.semibold))
            }
        }
        .task(id: retry) {
            guard resumedSelection == nil else { return }
            if retry == 0, let cached = DepartureOptionsCache.options[cacheKey] {
                options = cached
                isLoading = false
                return
            }
            isLoading = true
            failed = false
            defer { isLoading = false }
            guard let date = selected.departDate else { return }
            do {
                let network = try await GOBusGTFSSchedule.shared.raptorNetwork(on: date)
                let found = await JourneyDepartureOptions.options(in: network, legs: legs, index: index)
                guard !Task.isCancelled else { return }
                DepartureOptionsCache.store(found, for: cacheKey)
                options = found
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
        }
    }

    /// One trip's legs and the leg being chosen; reopening the same trip reuses its options.
    private var cacheKey: String {
        legs.map { "\($0.id)@\(Int($0.departDate?.timeIntervalSince1970 ?? 0))" }.joined(separator: ",") + "#\(index)"
    }

    private var displayOptions: [JourneyDepartureOptions.Option] {
        let other = options.filter { $0.leg.id != selected.id }
        return (other + [.init(leg: selected, trip: currentTrip)]).sorted {
            ($0.leg.departDate ?? .distantPast, $0.id) < ($1.leg.departDate ?? .distantPast, $1.id)
        }
    }

    @ViewBuilder
    private func departure(_ leg: GoViewModel.JourneyLeg, trip: GoViewModel.GoTrip?, now: Date, isSelected: Bool) -> some View {
        let color = journeyPanelColor(for: leg)
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        let hasDeparted = leg.departDate.map { $0 <= now } ?? false
        let showsSelectedFill = isSelected && !hasDeparted
        let tile = VStack(alignment: .leading, spacing: 7) {
            if leg.mode == .bus {
                JourneyBusRouteBadge(number: leg.lineCode ?? "GO", size: 34)
            } else {
                Label {
                    Text(leg.lineCode ?? "GO")
                } icon: {
                    JourneyGOLogo(height: 12)
                }
                .font(.caption.weight(.bold))
            }
            if let date = leg.departDate {
                let seconds = date.timeIntervalSince(now)
                let isCountdown = seconds > 0 && seconds <= 3600
                let time = date.formattedTransitTime(using: settings.timeFormat)
                let minutes = Int((seconds / 60).rounded(.up))
                if isCountdown {
                    Text(Duration.seconds(minutes * 60).formatted(.units(allowed: [.minutes], width: .abbreviated)))
                        .font(.system(size: numeralSize, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.55)
                    Text(time).font(.caption)
                } else {
                    Text(time)
                        .font(.system(size: numeralSize, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.55)
                }
                if journeyCalendar.startOfDay(for: date) > journeyCalendar.startOfDay(for: now) {
                    Text(journeyDay(date)).font(.caption)
                }
            }
            if !isSelected && trip == nil && !hasDeparted {
                Text("No connection to transfer").font(.caption.weight(.medium))
            }
            Spacer(minLength: 0)
            Text(hasDeparted ? "Departed" : "Scheduled")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 7).padding(.vertical, 4)
                .background(showsSelectedFill ? Color.white.opacity(0.17) : ShellTheme.fieldBackground, in: Capsule())
        }
        .foregroundStyle(showsSelectedFill ? Color.white : ShellTheme.primaryText)
        .frame(width: tileWidth, alignment: .leading)
        .padding(12)
        .frame(minHeight: Self.minimumTileHeight, alignment: .topLeading)
        .background(showsSelectedFill ? color : ShellTheme.cardBackground, in: shape)
        .overlay(shape.strokeBorder(showsSelectedFill ? Color.clear : (isSelected ? color : ShellTheme.cardBorder)))
        .opacity(hasDeparted ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])

        if !hasDeparted, !isSelected, let trip {
            Button {
                ShellHaptics.selection()
                onSelect(.init(index: index, trip: trip, options: displayOptions, horizontalOffset: horizontalOffset))
            } label: {
                tile
            }
            .buttonStyle(.plain)
        } else {
            tile
        }
    }
}

/// Equalizes card heights while letting the longest translated label wrap.
private struct DepartureTileRow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return CGSize(width: sizes.reduce(0) { $0 + $1.width } + CGFloat(max(0, sizes.count - 1)) * spacing,
                      height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for subview in subviews {
            let width = subview.sizeThatFits(.unspecified).width
            subview.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }
}

struct JourneyGOLogo: View {
    let height: CGFloat

    var body: some View {
        Image("GO_Transit_white")
            .renderingMode(.template)
            .resizable().scaledToFit()
            .frame(height: height)
            .accessibilityHidden(true)
    }
}

struct JourneyBusRouteBadge: View {
    let number: String
    let size: CGFloat
    /// Closed filters sit beside 15pt text. The menu keeps the stacked GO logo.
    var showsLogo: Bool = true

    var body: some View {
        Group {
            if showsLogo {
                VStack(spacing: 2) {
                    JourneyGOLogo(height: size * 0.19)
                    numberLabel
                }
            } else {
                numberLabel
            }
        }
        .frame(width: size, height: size)
        .busRouteCircle(number)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("GO bus route \(number)")
    }

    private var numberLabel: some View {
        Text(number)
            .font(.system(size: showsLogo ? size * 0.37 : size * 0.46, weight: .bold, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, showsLogo ? 4 : 2)
    }
}

func journeyRouteColor(for leg: GoViewModel.JourneyLeg) -> Color {
    leg.mode == .bus ? GOBusRouteColor.fill(for: leg.lineCode ?? "")
        : GOLine.find(code: leg.lineCode)?.displayColor ?? Color(hex: "00853E")
}

func journeyPanelColor(for leg: GoViewModel.JourneyLeg) -> Color {
    // Darken bright route colors to give white type sufficient contrast.
    journeyRouteColor(for: leg).mix(with: .black, by: 0.42, in: .perceptual)
}

private var journeyCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Toronto") ?? .current
    return calendar
}

private func journeyDay(_ date: Date) -> String {
    var style = Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day()
    style.timeZone = journeyCalendar.timeZone
    return date.formatted(style)
}

/// Departure choices per trip, so reopening Trip Details doesn't replan them.
@MainActor
private enum DepartureOptionsCache {
    static var options: [String: [JourneyDepartureOptions.Option]] = [:]

    static func store(_ found: [JourneyDepartureOptions.Option], for key: String) {
        if options.count >= 24 { options.removeAll() }
        options[key] = found
    }
}

// Shares the live tile’s width, corner radius and minimum height in both loading phases.
extension ShellJourneyDeparturePicker {
    struct SkeletonTile: View {
        @ScaledMetric(relativeTo: .body) private var tileWidth: CGFloat = 124

        var body: some View {
            VStack(alignment: .leading, spacing: 7) {
                ShellSkeleton.capsule(width: 52, height: 16)
                ShellSkeleton.block(width: 92, height: 40, cornerRadius: 8)
                ShellSkeleton.block(width: 60, height: 12)
                Spacer(minLength: 0)
                ShellSkeleton.capsule(width: 72, height: 20)
            }
            .frame(width: tileWidth, alignment: .leading)
            .padding(12)
            .frame(minHeight: ShellJourneyDeparturePicker.minimumTileHeight, alignment: .topLeading)
            .background(ShellTheme.cardBackground,
                        in: RoundedRectangle(cornerRadius: ShellJourneyDeparturePicker.cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: ShellJourneyDeparturePicker.cornerRadius, style: .continuous)
                    .strokeBorder(ShellTheme.cardBorder)
            }
        }
    }
}
