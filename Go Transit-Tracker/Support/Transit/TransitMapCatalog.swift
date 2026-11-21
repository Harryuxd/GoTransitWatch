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
    static var all: [TransitMapDocument] {
        [
            TransitMapDocument(
                id: "regional-overview",
                title: String(localized: "GO regional overview", comment: "Reference transit map title: GO regional overview"),
                subtitle: String(localized: "Trains and connecting services", comment: "Reference transit map subtitle: Trains and connecting services"),
                resourceName: "GO-Regional-Overview"
            ),
            TransitMapDocument(
                id: "regional-trains",
                title: String(localized: "GO train network", comment: "Reference transit map title: GO train network"),
                subtitle: String(localized: "Rail lines and stations", comment: "Reference transit map subtitle: Rail lines and stations"),
                resourceName: "GO-Regional-Trains"
            ),
            TransitMapDocument(
                id: "regional-bus",
                title: String(localized: "GO bus network", comment: "Reference transit map title: GO bus network"),
                subtitle: String(localized: "Regional bus routes", comment: "Reference transit map subtitle: Regional bus routes"),
                resourceName: "GO-Regional-Bus"
            ),
            TransitMapDocument(
                id: "union-concourse",
                title: String(localized: "Union Station concourse", comment: "Reference transit map title: Union Station concourse. Keep 'Union Station' untranslated."),
                subtitle: String(localized: "Concourse and street level", comment: "Reference transit map subtitle: Concourse and street level"),
                resourceName: "Union-Concourse"
            ),
            TransitMapDocument(
                id: "union-lower",
                title: String(localized: "Union Station lower level", comment: "Reference transit map title: Union Station lower level. Keep 'Union Station' untranslated."),
                subtitle: String(localized: "Lower level layout", comment: "Reference transit map subtitle: Lower level layout"),
                resourceName: "Union-Lower-Level"
            ),
        ]
    }
}
