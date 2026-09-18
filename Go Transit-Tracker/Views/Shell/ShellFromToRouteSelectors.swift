//
//  ShellFromToRouteSelectors.swift
//  Go Transit-Tracker
//
//  Shared From / swap / To row used by Routes and UP Express shell tabs.
//

import SwiftUI

struct ShellRouteStationMenuOption: Identifiable, Equatable {
    let id: String
    let menuTitle: String
    let fieldTitle: String
}

struct ShellRouteStationPickerField: View {
    let label: String
    let fieldTitle: String
    let options: [ShellRouteStationMenuOption]
    let onPick: (ShellRouteStationMenuOption) -> Void

    var body: some View {
        Menu {
            ForEach(options) { item in
                Button(item.menuTitle) {
                    onPick(item)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
                HStack(spacing: 6) {
                    Text(fieldTitle)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ShellTheme.tertiaryText)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ShellTheme.fieldBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

struct ShellFromToSelectorRow: View {
    let fromLabel: String
    let fromFieldTitle: String
    let fromOptions: [ShellRouteStationMenuOption]
    let onPickFrom: (ShellRouteStationMenuOption) -> Void

    let toLabel: String
    let toFieldTitle: String
    let toOptions: [ShellRouteStationMenuOption]
    let onPickTo: (ShellRouteStationMenuOption) -> Void

    var canSwap: Bool
    var onSwap: () -> Void
    var swapAccessibilityLabel: String = "Swap stations"

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            ShellRouteStationPickerField(
                label: fromLabel,
                fieldTitle: fromFieldTitle,
                options: fromOptions,
                onPick: onPickFrom
            )

            Button(action: onSwap) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(canSwap ? ShellTheme.primaryText : ShellTheme.tertiaryText)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .disabled(!canSwap)
            .accessibilityLabel(swapAccessibilityLabel)

            ShellRouteStationPickerField(
                label: toLabel,
                fieldTitle: toFieldTitle,
                options: toOptions,
                onPick: onPickTo
            )
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.bottom, 6)
    }
}
