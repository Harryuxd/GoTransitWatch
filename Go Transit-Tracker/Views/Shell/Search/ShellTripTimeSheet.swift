//
//  ShellTripTimeSheet.swift
//  Go Transit-Tracker
//
//  Depart at or arrive by, with a date and time wheel.
//

import SwiftUI

struct ShellTripTimeSheet: View {
    let current: SearchTripTime
    /// False before a trip is chosen, when there is nothing to find yet.
    let findsTrips: Bool
    let onApply: (SearchTripTime) -> Void

    @Environment(\.dismiss) private var dismiss
    @Namespace private var underline
    @State private var arrives: Bool
    @State private var date: Date
    /// The sheet is exactly as tall as what's in it.
    @State private var contentHeight: CGFloat = 390
    private let range: ClosedRange<Date>

    init(current: SearchTripTime, findsTrips: Bool, onApply: @escaping (SearchTripTime) -> Void) {
        self.current = current
        self.findsTrips = findsTrips
        self.onApply = onApply
        let now = Date()
        range = now.addingTimeInterval(-60)...(Calendar.current.date(byAdding: .day, value: 14, to: now) ?? now)
        _date = State(initialValue: max(current.date ?? now, now))
        if case .arriveBy = current { _arrives = State(initialValue: true) } else { _arrives = State(initialValue: false) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack(spacing: 32) {
                    segment("Depart at", selected: !arrives) { arrives = false }
                    segment("Arrive by", selected: arrives) { arrives = true }
                }
                .padding(.top, 30)

                DatePicker("Date and time", selection: $date, in: range)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)

                VStack(spacing: 4) {
                    Button { apply(arrives ? .arriveBy(minute(date)) : .departAt(minute(date))) } label: {
                        Text(findsTrips ? "Find trips" : "Done")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .modifier(ShellRoutesNextServiceDayButtonChrome())
                    }
                    .buttonStyle(.plain)
                    if current != .now {
                        Button { apply(.now) } label: {
                            Text("Depart now")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ShellTheme.primaryText)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, current == .now ? 12 : 0)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(ShellTheme.sheetBackground)
        .presentationDetents([.height(contentHeight)])
        .presentationDragIndicator(.visible)
    }

    private func segment(_ title: LocalizedStringKey, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            ShellHaptics.selection()
            withAnimation(ShellAddRouteModel.chainAnimation) { action() }
        } label: {
            Text(title)
                .font(.body.weight(.bold))
                .foregroundStyle(selected ? ShellTheme.primaryText : ShellTheme.secondaryText)
                .fixedSize()
                .frame(minHeight: 44)
                .overlay(alignment: .bottom) {
                    if selected {
                        Capsule()
                            .fill(ShellTheme.accent)
                            .frame(height: 3)
                            .matchedGeometryEffect(id: "underline", in: underline)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func minute(_ date: Date) -> Date {
        Calendar.current.dateInterval(of: .minute, for: date)?.start ?? date
    }

    private func apply(_ time: SearchTripTime) {
        ShellHaptics.selection()
        // Departing this minute is departing now.
        if case .departAt(let date) = time, date <= Date() { onApply(.now) } else { onApply(time) }
        dismiss()
    }
}

struct ShellTripTimeLabel: View {
    @Environment(\.locale) private var locale
    let time: SearchTripTime
    let timeFormat: AppSettings.TimeFormat

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: title(compact: locale.language.languageCode?.identifier == "en"))
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(ShellPlacesStyle.ink)
                .accessibilityHidden(true)
        }
        .foregroundStyle(ShellTheme.primaryText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: title()))
    }

    private func title(compact: Bool = false) -> String {
        switch time {
        case .now: String(localized: "Depart now")
        case .departAt(let date):
            if Calendar.current.isDateInTomorrow(date) {
                compact ? String(localized: "Depart tmr, \(clock(date))", comment: "Compact English label for departing tomorrow, followed by the full clock time.")
                    : String(localized: "Depart tomorrow, \(clock(date))", comment: "Chosen departure time, e.g. 'Depart tomorrow, 5:30 PM'.")
            } else {
                String(localized: "Depart \(text(date))", comment: "Chosen departure time, e.g. 'Depart 5:30 PM' or 'Depart Nov 28, 5:30 PM'.")
            }
        case .arriveBy(let date):
            if Calendar.current.isDateInTomorrow(date) {
                compact ? String(localized: "Arrive tmr by \(clock(date))", comment: "Compact English label for arriving by a time tomorrow, followed by the full clock time.")
                    : String(localized: "Arrive tomorrow by \(clock(date))", comment: "Chosen arrival time, e.g. 'Arrive tomorrow by 5:30 PM'.")
            } else {
                String(localized: "Arrive by \(text(date))", comment: "Chosen arrival time, e.g. 'Arrive by 5:30 PM'.")
            }
        }
    }

    private func clock(_ date: Date) -> String { date.formattedTransitTime(using: timeFormat) }

    private func text(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return clock(date) }
        return "\(date.formatted(.dateTime.month(.abbreviated).day().locale(.autoupdatingCurrent))), \(clock(date))"
    }
}
