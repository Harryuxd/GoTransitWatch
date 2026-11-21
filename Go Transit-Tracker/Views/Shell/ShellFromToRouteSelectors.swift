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
    /// True while the *other* field in the row is being picked — this field
    /// collapses down to a small chip to give the active field room to breathe.
    var isShrunk: Bool = false
    /// Notifies the parent row when this field's popover opens/closes so it can
    /// shrink the sibling field.
    var onActiveChange: (Bool) -> Void = { _ in }
    @State private var isPresentingStations = false
    @ScaledMetric(relativeTo: .body) private var stationRowHeight: CGFloat = 48

    var body: some View {
        Button {
            isPresentingStations = true
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                if !isShrunk {
                    Text(LocalizedStringKey(label))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ShellTheme.tertiaryText)
                        .transition(.opacity)
                }
                HStack(spacing: 6) {
                    Text(fieldTitle)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !isShrunk {
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ShellTheme.tertiaryText)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: isShrunk ? nil : .infinity, alignment: .leading)
            .background(ShellTheme.fieldBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: isShrunk, vertical: false)
        .accessibilityLabel(label)
        .accessibilityValue(fieldTitle)
        .onChange(of: isPresentingStations) { _, presenting in
            onActiveChange(presenting)
        }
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
            .frame(width: 250, height: min(420, CGFloat(options.count) * stationRowHeight + 16))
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

    private enum ActiveField { case from, to }
    @State private var activeField: ActiveField?

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            ShellRouteStationPickerField(
                label: fromLabel,
                fieldTitle: fromFieldTitle,
                selectedID: fromSelectedID,
                options: fromOptions,
                onPick: onPickFrom,
                isShrunk: activeField == .to,
                onActiveChange: { presenting in
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        activeField = presenting ? .from : nil
                    }
                }
            )
            .frame(maxWidth: activeField == .to ? nil : .infinity)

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
                onPick: onPickTo,
                isShrunk: activeField == .from,
                onActiveChange: { presenting in
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        activeField = presenting ? .to : nil
                    }
                }
            )
            .frame(maxWidth: activeField == .from ? nil : .infinity)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.bottom, 6)
    }
}
