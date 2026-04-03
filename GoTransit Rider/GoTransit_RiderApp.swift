//
//  GoTransit_RiderApp.swift
//  GoTransit Rider
//
//  Created by Harry Fatukasi on 2026-04-02.
//

import SwiftUI
import CoreData

@main
struct GoTransit_RiderApp: App {
    let persistenceController = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
        }
    }
}
