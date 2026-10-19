import WidgetKit
import SwiftUI

@main
struct GoTransitWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NextTrainComplication()
    }
}

struct NextTrainComplication: Widget {
    static let kind = "NextTrainComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: NextTrainProvider()) { entry in
            NextTrainComplicationView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Next GO Train")
        .description("Your next departure on the route you last used.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}
