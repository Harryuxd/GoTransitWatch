//
//  TransitMapCatalog.swift
//  Bundled GO / Union reference maps (PDF).
//

import Foundation

struct TransitMapDocument: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String?
    /// PDF file name inside `Resources/TransitMaps/`.
    let resourceName: String

    var bundleURL: URL? {
        Bundle.main.url(
            forResource: resourceName,
            withExtension: "pdf",
            subdirectory: "Resources/TransitMaps"
        ) ?? Bundle.main.url(forResource: resourceName, withExtension: "pdf")
    }
}

enum TransitMapCatalog {
    static let all: [TransitMapDocument] = [
        TransitMapDocument(
            id: "regional-overview",
            title: "GO regional overview",
            subtitle: "Trains and connecting services",
            resourceName: "GO-Regional-Overview"
        ),
        TransitMapDocument(
            id: "regional-trains",
            title: "GO train network",
            subtitle: "Rail lines and stations",
            resourceName: "GO-Regional-Trains"
        ),
        TransitMapDocument(
            id: "regional-bus",
            title: "GO bus network",
            subtitle: "Regional bus routes",
            resourceName: "GO-Regional-Bus"
        ),
        TransitMapDocument(
            id: "union-concourse",
            title: "Union Station — concourse",
            subtitle: "Concourse and street level",
            resourceName: "Union-Concourse"
        ),
        TransitMapDocument(
            id: "union-lower",
            title: "Union Station — lower level",
            subtitle: "Lower level layout",
            resourceName: "Union-Lower-Level"
        ),
    ]
}
