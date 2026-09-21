//
//  GoCompactServiceDatePicker.swift
//  Classic GO UI experiment screens — styled date button + compact picker overlay.
//

import SwiftUI

struct GoCompactServiceDatePicker<Label: View>: View {
    @ObservedObject var viewModel: GoViewModel
    var tint: Color = Color.lime
    @ViewBuilder var label: () -> Label

    private var selection: Binding<Date> {
        Binding(
            get: { viewModel.selectedServiceDate },
            set: { viewModel.setSelectedServiceDate($0) }
        )
    }

    var body: some View {
        ShellCompactServiceDatePicker(selection: selection, tint: tint, label: label)
    }
}

extension GoCompactServiceDatePicker where Label == GoToolbarCapsuleDateLabel {
    init(viewModel: GoViewModel, tint: Color = Color.lime) {
        self.viewModel = viewModel
        self.tint = tint
        self.label = { GoToolbarCapsuleDateLabel(date: viewModel.selectedServiceDate) }
    }
}

struct GoToolbarCapsuleDateLabel: View {
    let date: Date

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "calendar")
                .font(.system(size: 13, weight: .semibold))
            Text(date.formatted(.dateTime.month(.abbreviated).day()))
                .font(.system(size: 13, weight: .bold, design: .monospaced))
        }
        .foregroundColor(Color(UIColor.label))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(UIColor.secondarySystemBackground), in: Capsule())
        .overlay(Capsule().stroke(Color(UIColor.separator).opacity(0.4), lineWidth: 1))
    }
}

struct GoModernCardDateLabel: View {
    let date: Date

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "calendar")
                .font(.system(size: 12, weight: .semibold))
            Text(date.formatted(.dateTime.month(.abbreviated).day()))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
            Image(systemName: "chevron.down")
                .font(.system(size: 10, weight: .bold))
        }
        .foregroundColor(.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(UIColor.secondarySystemBackground), in: Capsule())
    }
}

struct GoMetroLineDateLabel: View {
    let date: Date
    let tint: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "calendar")
                .font(.system(size: 13))
            Text(date.formatted(.dateTime.month(.abbreviated).day()))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
        }
        .foregroundColor(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(0.12), in: Capsule())
    }
}

struct GoSolariDateLabel: View {
    let date: Date
    var tint: Color = Color("BoardAmberLED")

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "calendar")
                .font(.system(size: 12))
            Text(date.formatted(.dateTime.month(.abbreviated).day()))
                .font(.system(size: 12, weight: .bold, design: .monospaced))
        }
        .foregroundColor(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
    }
}
