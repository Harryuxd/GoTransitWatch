//
//  CompactServiceDatePickerRepresentable.swift
//  Go Transit-Tracker
//
//  UIKit compact date picker — presents Apple’s calendar popover (not a custom
//  sheet). Hosted invisibly behind a custom label; `openToken` changes trigger
//  the calendar so a single tap on the label opens it.
//

import SwiftUI
import UIKit

struct CompactServiceDatePickerRepresentable: UIViewRepresentable {
    @Binding var date: Date
    var minimumDate: Date
    var maximumDate: Date
    var tint: UIColor
    /// Increment to open the compact picker’s calendar UI on the next update.
    var openToken: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(date: $date)
    }

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .date
        picker.preferredDatePickerStyle = .compact
        picker.minimumDate = minimumDate
        picker.maximumDate = maximumDate
        picker.tintColor = tint
        picker.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        context.coordinator.lastOpenToken = openToken
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        let day = Calendar.current.startOfDay(for: date)
        if picker.date != day {
            picker.date = day
        }
        picker.minimumDate = minimumDate
        picker.maximumDate = maximumDate
        picker.tintColor = tint

        if openToken != context.coordinator.lastOpenToken {
            context.coordinator.lastOpenToken = openToken
            DispatchQueue.main.async {
                Self.openCompactCalendar(for: picker)
            }
        }
    }

    final class Coordinator: NSObject {
        @Binding var date: Date
        var lastOpenToken = 0

        init(date: Binding<Date>) {
            _date = date
        }

        @objc func changed(_ picker: UIDatePicker) {
            date = Calendar.current.startOfDay(for: picker.date)
        }
    }

    /// The compact picker renders a private button that opens the calendar; tap it.
    private static func openCompactCalendar(for picker: UIDatePicker) {
        func findButton(in view: UIView) -> UIButton? {
            if let button = view as? UIButton { return button }
            for subview in view.subviews {
                if let found = findButton(in: subview) { return found }
            }
            return nil
        }
        findButton(in: picker)?.sendActions(for: .touchUpInside)
    }
}
