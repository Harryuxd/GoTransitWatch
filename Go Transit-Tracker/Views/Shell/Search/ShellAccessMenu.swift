//
//  ShellAccessMenu.swift
//  Go Transit-Tracker
//
//  What a rider can do about the walk or drive between a place and a GO stop.
//  Equatable, and on a small button: a menu rebuilt by a board refresh closes or jumps.
//

import SwiftUI

struct ShellAccessMenu: View, Equatable {
    let from: RideEnd
    let to: RideEnd
    let walks: Bool
    let stops: [Stop]
    let onShowOnMap: () -> Void
    let onUseStop: (String) -> Void
    @Environment(\.openURL) private var openURL

    struct Stop: Equatable, Identifiable {
        let id: String
        let name: String
        let detail: String
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.from == rhs.from && lhs.to == rhs.to && lhs.walks == rhs.walks && lhs.stops == rhs.stops
    }

    var body: some View {
        Menu {
            Button("Show on map", systemImage: "map", action: onShowOnMap)
            Section(walks ? "Walk" : "Drive") {
                Button("Apple Maps", image: ImageResource(name: "AppleMapsIcon", bundle: .main)) {
                    RideLinks.openAppleMaps(from: from, to: to, travel: walks ? .walk : .drive)
                }
                Button("Google Maps", image: ImageResource(name: "GoogleMapsIcon", bundle: .main)) {
                    if let url = RideLinks.googleMaps(from: from, to: to, travel: walks ? .walk : .drive) { openURL(url) }
                }
                // Waze drives, and only from where the rider is.
                if !walks, from.isCurrentLocation {
                    Button("Waze", image: ImageResource(name: "WazeIcon", bundle: .main)) {
                        if let url = RideLinks.waze(to: to) { openURL(url) }
                    }
                }
            }
            if !stops.isEmpty {
                Menu {
                    ForEach(stops) { stop in
                        Button { onUseStop(stop.id) } label: {
                            Text(verbatim: stop.name)
                            Text(verbatim: stop.detail)
                        }
                    }
                } label: {
                    Label("Other stops", systemImage: "arrow.triangle.swap")
                }
            }
        } label: {
            Image(systemName: "chevron.up.chevron.down")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ShellTheme.secondaryText)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("More")
    }
}
