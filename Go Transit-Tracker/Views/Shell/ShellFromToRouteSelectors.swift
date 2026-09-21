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
    let selectedID: String
    let options: [ShellRouteStationMenuOption]
    let onPick: (ShellRouteStationMenuOption) -> Void
    @State private var isPresentingStations = false

    var body: some View {
        Button {
            isPresentingStations = true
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
                        .truncationMode(.tail)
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
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(fieldTitle)
        .popover(isPresented: $isPresentingStations) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(options) { item in
                            Button {
                                onPick(item)
                                isPresentingStations = false
                            } label: {
                                HStack(spacing: 12) {
                                    Text(item.menuTitle)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 8)
                                    Image(systemName: "checkmark")
                                        .fontWeight(.semibold)
                                        .foregroundStyle(ShellTheme.accent)
                                        .opacity(item.id == selectedID ? 1 : 0)
                                        .accessibilityHidden(true)
                                }
                                .font(.body)
                                .foregroundStyle(ShellTheme.primaryText)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(item.id == selectedID ? .isSelected : [])
                            .id(item.id)
                        }
                    }
                }
                .onAppear { proxy.scrollTo(selectedID, anchor: .center) }
            }
            .frame(width: 250, height: 420)
            .presentationCompactAdaptation(.popover)
        }
    }
}

struct ShellFromToSelectorRow: View {
    let fromLabel: String
    let fromFieldTitle: String
    let fromSelectedID: String
    let fromOptions: [ShellRouteStationMenuOption]
    let onPickFrom: (ShellRouteStationMenuOption) -> Void

    let toLabel: String
    let toFieldTitle: String
    let toSelectedID: String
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
                selectedID: fromSelectedID,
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
                selectedID: toSelectedID,
                options: toOptions,
                onPick: onPickTo
            )
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.bottom, 6)
    }
}
