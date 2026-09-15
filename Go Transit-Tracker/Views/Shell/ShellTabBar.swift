//
//  ShellTabBar.swift
//  Go Transit-Tracker
//
//  Flighty-style floating chrome for the V2 shell: an icon-only tab capsule
//  (My Trains, Trips, Tracking, Map, Settings) plus a separate circular search
//  button. Renders in front of the sheet; new full-screen overlays cover it.
//

import SwiftUI

struct ShellTabBar: View {
    @Binding var selection: AppSection
    var onSearch: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            tabCapsule
            searchButton
        }
    }

    private var tabCapsule: some View {
        HStack(spacing: 2) {
            ForEach(AppSection.visibleSections) { section in
                Button {
                    selection = section
                } label: {
                    Image(systemName: section.systemImage)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(selection == section ? ShellTheme.accent : ShellTheme.tertiaryText)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.title)
                .accessibilityAddTraits(selection == section ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
        .background(.regularMaterial, in: Capsule())
        .overlay { Capsule().stroke(ShellTheme.cardBorder, lineWidth: 1) }
        .shadow(color: Color.black.opacity(0.12), radius: 16, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Primary navigation")
    }

    private var searchButton: some View {
        Button(action: onSearch) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 58, height: 58)
                .background(.regularMaterial, in: Circle())
                .overlay { Circle().stroke(ShellTheme.cardBorder, lineWidth: 1) }
                .shadow(color: Color.black.opacity(0.12), radius: 16, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Search trains and stations")
    }
}
