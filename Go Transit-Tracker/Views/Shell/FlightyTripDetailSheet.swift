//
//  FlightyTripDetailSheet.swift
//  Go Transit-Tracker
//
//  Trip-detail overlay for the V2 shell. Composes the existing `TripDetailView`
//  (Flighty header with GO logo + trip number + close, route header, live
//  Depart/Arrive times, platform chips, the stop-spine "train path", route map,
//  and Remind / Track actions) and forces a light color scheme so the dynamic
//  `FlightyTheme` tokens render on white — the Image 11 look — with no fork of
//  the Metrolinx trip logic.
//
//  TripDetailView's built-in close (X) calls `dismiss()`, which dismisses this
//  full-screen cover and pops the shell overlay.
//

import SwiftUI

struct FlightyTripDetailSheet: View {
    let selection: TripDetailSelection

    var body: some View {
        NavigationStack {
            TripDetailView(trip: selection.trip, from: selection.from, to: selection.to)
        }
        .environment(\.colorScheme, .light)
    }
}
