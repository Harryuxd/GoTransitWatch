//
//  ShellAddedToMyTrainsToast.swift
//  Go Transit-Tracker
//
//  Flighty-style “Added to My Trains” toast above the tab bar.
//

import SwiftUI

struct ShellMyTrainsAddedNotice: Equatable, Identifiable {
    let id = UUID()
    let tripDetailSelection: TripDetailSelection
}

struct ShellAddedToMyTrainsToast: View {
    let onViewTrip: () -> Void

    var body: some View {
        Button(action: onViewTrip) {
            HStack(spacing: 8) {
                Image(systemName: "eye.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)

                HStack(spacing: 0) {
                    Text("Added to ")
                        .foregroundStyle(ShellTheme.secondaryText)
                    Text("My Trains")
                        .foregroundStyle(ShellTheme.primaryText)
                }
                .font(.system(size: 14, weight: .semibold))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .shellGlassCapsule()
        }
        .buttonStyle(.plain)
        .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
        .accessibilityLabel("Added to My Trains. View trip.")
    }
}

/// Offers the new seasonal app icon — tap to switch. We never apply a seasonal
/// icon automatically: iOS's own confirmation always says "**You** have changed
/// the icon…", so the rider needs to actually tap this for that to be true.
struct ShellSeasonalIconToast: View {
    let message: String
    let onSwitch: () -> Void

    var body: some View {
        Button(action: onSwitch) {
            HStack(spacing: 8) {
                Text(message)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .multilineTextAlignment(.leading)

                Image(systemName: "chevron.right.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.secondaryText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .shellGlassCapsule()
        }
        .buttonStyle(.plain)
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .accessibilityLabel(message)
        .accessibilityHint("Switches the app icon")
    }
}

struct ShellOfflineNoticeToast: View {
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color.red)

            Text(message)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .shellGlassCapsule()
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .accessibilityLabel(message)
    }
}

