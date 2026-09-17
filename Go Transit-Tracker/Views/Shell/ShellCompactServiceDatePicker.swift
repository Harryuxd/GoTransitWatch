//
//  ShellCompactServiceDatePicker.swift
//  Go Transit-Tracker
//
//  Compact `DatePicker` popover with a custom visible label (chevron row, circle, etc.).
//

import SwiftUI

struct ShellCompactServiceDatePicker<Label: View>: View {
    var title: String = "Service date"
    @Binding var selection: Date
    @ViewBuilder var label: () -> Label

    private var dayBinding: Binding<Date> {
        Binding(
            get: { Calendar.current.startOfDay(for: selection) },
            set: { selection = Calendar.current.startOfDay(for: $0) }
        )
    }

    var body: some View {
        label()
            .overlay {
                DatePicker(title, selection: dayBinding, displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .opacity(0.02)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .tint(ShellTheme.accent)
            .accessibilityLabel(title)
            .accessibilityValue(selection.formatted(date: .abbreviated, time: .omitted))
    }
}
