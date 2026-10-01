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

