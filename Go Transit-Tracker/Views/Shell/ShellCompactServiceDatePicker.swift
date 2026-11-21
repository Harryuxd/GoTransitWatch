//
//  ShellCompactServiceDatePicker.swift
//  Go Transit-Tracker
//
//  Custom shell label (Today row, Union calendar circle, …) that opens Apple’s
//  compact date-picker calendar. A UIKit `.compact` `UIDatePicker` is hosted
//  inline (invisible, sized over the label) so its calendar popover presents
//  from the sheet’s own view controller — SwiftUI’s compact overlay silently
//  fails to present inside the always-on V2 home sheet, and hosting over the
//  Metal map caused "Failed to acquire drawable".
//

import SwiftUI

struct ShellCompactServiceDatePicker<Label: View>: View {
    var accessibilityTitle: String = String(localized: "Service date")
    @Binding var selection: Date
    var allowedRange: ClosedRange<Date> = Self.defaultAllowedRange
    var tint: Color = ShellTheme.accent
    /// When true, tapping runs `onLocked` (the Pro paywall) instead of opening the calendar.
    var isLocked: Bool = false
    var onLocked: (() -> Void)? = nil
    @ViewBuilder var label: () -> Label

    /// Bumped on each tap so the hosted picker opens its calendar once per tap.
    @State private var openToken = 0

    private var dayBinding: Binding<Date> {
        Binding(
            get: { Calendar.current.startOfDay(for: selection) },
            set: { selection = Calendar.current.startOfDay(for: $0) }
        )
    }

    var body: some View {
        Button {
            if isLocked {
                onLocked?()
                return
            }
            openToken &+= 1
        } label: {
            label()
                .contentShape(Rectangle())
                .overlay {
                    if !isLocked {
                        CompactServiceDatePickerRepresentable(
                            date: dayBinding,
                            minimumDate: allowedRange.lowerBound,
                            maximumDate: allowedRange.upperBound,
                            tint: UIColor(tint),
                            openToken: openToken
                        )
                        // System calendar anchors here; keep it invisible + non-interactive
                        // so our custom label owns the tap.
                        .opacity(0.02)
                        .allowsHitTesting(false)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue(selection.formatted(date: .abbreviated, time: .omitted))
        .accessibilityAddTraits(.isButton)
    }

    static var defaultAllowedRange: ClosedRange<Date> {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let past = calendar.date(byAdding: .day, value: -7, to: today) ?? today
        let future = calendar.date(byAdding: .day, value: 14, to: today) ?? today
        return past...future
    }
}

/// Routes / UP Express — “Today” (or formatted date) + chevron.
struct ShellServiceDateChevronLabel: View {
    let date: Date

    private var title: String {
        if Calendar.current.isDateInToday(date) {
            return String(localized: "Today")
        }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .bold))
        }
        .foregroundStyle(ShellTheme.secondaryText)
    }
}
