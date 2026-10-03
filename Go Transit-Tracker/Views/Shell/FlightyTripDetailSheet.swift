//
//  FlightyTripDetailSheet.swift
//  Go Transit-Tracker
//
//  Trip-detail overlay for the V2 shell. Composes the existing `TripDetailView`
//  (Flighty header with GO logo + trip number + close, route header, live
//  Depart/Arrive times, platform chips, the stop-spine "train path", route map,
//  and Remind / Track actions). The color scheme follows Settings → Appearance
//  (applied at the sheet presentation), with no fork of the Metrolinx trip logic.
//
//  TripDetailView's built-in close (X) calls `dismiss()`, which dismisses this
//  full-screen cover and pops the shell overlay.
//

import SwiftUI

struct FlightyTripDetailSheet: View {
    let selection: TripDetailSelection

    var body: some View {
        Group {
        if ShellTripDetailPerfExperiment.blankSheet {
            ShellTripDetailBlankSheet()
        } else if selection.trip.mode == .bus {
            ShellBusTripDetailView(
                trip: selection.trip,
                from: selection.from,
                to: selection.to
            )
        } else {
            ShellTripDetailView(
                trip: selection.trip,
                from: selection.from,
                to: selection.to,
                focusServiceAlerts: selection.focusServiceAlerts
            )
                .environmentObject(AlertsFeed.shared)
        }
        }
        .onAppear {
            AppStoreReviewPromptCoordinator.shared.registerTripDetailOpened(
                trip: selection.trip,
                from: selection.from,
                to: selection.to
            )
        }
    }
}

/// Empty trip-detail surface — same sheet stack, zero Metrolinx / map / spine work.
private struct ShellTripDetailBlankSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ShellTheme.sheetBackground
                .ignoresSafeArea()

            Text("Blank sheet (perf test)")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(ShellTheme.secondaryText)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .frame(width: 36, height: 36)
                    .background(ShellTheme.cardBackground, in: Circle())
                    .overlay { Circle().stroke(ShellTheme.cardBorder, lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .padding(.top, 12)
            .padding(.trailing, 16)
            .accessibilityLabel("Close")
        }
    }
}
