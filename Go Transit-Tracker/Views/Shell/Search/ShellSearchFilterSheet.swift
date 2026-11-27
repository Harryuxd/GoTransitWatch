//
//  ShellSearchFilterSheet.swift
//  Go Transit-Tracker
//
//  All / Buses / Trains and direct trips only, for Search results.
//

import SwiftUI

struct ShellSearchFilterSheet: View {
    @ObservedObject var model: ShellAddRouteModel
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var contentHeight: CGFloat = 340

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Text("Filters")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 30)
                    .padding(.bottom, 8)
                mode(.both, "All", symbol: "circle.grid.2x2")
                mode(.buses, "Buses", symbol: "bus.fill")
                mode(.trains, "Trains", symbol: "tram.fill")
                Divider().padding(.vertical, 6)
                Toggle(isOn: Binding(
                    get: { settings.searchDirectOnly },
                    set: { enabled in
                        ShellHaptics.selection()
                        settings.searchDirectOnly = enabled
                        AppAnalytics.logEvent(.searchDirectOnlyToggled(enabled: enabled))
                    }
                )) {
                    Text("Direct trips only")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                }
                .tint(ShellTheme.accent)
                .frame(minHeight: 48)
                .accessibilityHint("Hides trips that need a transfer")
                Button { dismiss() } label: {
                    Text("Done")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .modifier(ShellRoutesNextServiceDayButtonChrome())
                }
                .buttonStyle(.plain)
                .padding(.top, 12)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(ShellTheme.sheetBackground)
        .presentationDetents([.height(contentHeight)])
        .presentationDragIndicator(.visible)
    }

    private func mode(_ value: RouteServiceMode, _ title: LocalizedStringKey, symbol: String) -> some View {
        Button { model.setServiceMode(value) } label: {
            HStack {
                label(title, symbol: symbol)
                Spacer(minLength: 8)
                if model.serviceMode == value {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(ShellTheme.accent)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.serviceMode == value ? .isSelected : [])
    }

    private func label(_ title: LocalizedStringKey, symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(ShellPlacesStyle.ink)
                .frame(width: 26)
                .accessibilityHidden(true)
            Text(title).font(.body.weight(.semibold))
        }
        .foregroundStyle(ShellTheme.primaryText)
    }
}
