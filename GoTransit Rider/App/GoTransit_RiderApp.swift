//
//  GoTransit_RiderApp.swift
//  GoTransit Rider
//
//  Created by Harry Fatukasi on 2026-04-02.
//

import SwiftUI

@main
struct GoTransit_RiderApp: App {
    var body: some Scene {
        WindowGroup {
            RootTabView()
                .preferredColorScheme(.light)
                .fontDesign(.rounded)   // SF Pro Rounded throughout the app
        }
    }
}
