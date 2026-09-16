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
        ShellTripDetailView(trip: selection.trip, from: selection.from, to: selection.to)
    }
}
