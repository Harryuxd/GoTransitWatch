//
//  ShellPopularStationsStrip.swift
//  Go Transit-Tracker
//
//  Horizontal popular-station chips (Union, Clarkson, …) for Plan trip.
//

import SwiftUI

struct ShellPopularStationsStrip: View {
    var currentFromStopCode: String?
    let onSelect: (GOStation) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ShellRouteSearch.popularStationCodes, id: \.self) { code in
                    if let station = GOStation.station(forStopCode: code) {
                        Button {
                            guard station.stopCode != currentFromStopCode else { return }
                            onSelect(station)
                        } label: {
                            Text(station.contextMenuName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(ShellTheme.primaryText)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(ShellTheme.fieldBackground, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 4)
        }
    }
}
