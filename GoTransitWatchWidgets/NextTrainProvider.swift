import WidgetKit
import SwiftUI

struct NextTrainEntry: TimelineEntry {
    let date: Date
    let routeFromCode: String
    let routeToCode: String
    /// Upcoming departures as of `date`, soonest first.
    let departures: [WidgetDepartureItem]
    let timeFormat: AppSettings.TimeFormat
    let isLocked: Bool
    let message: String?

    var next: WidgetDepartureItem? { departures.first }
}

/// Reads the route the iPhone last used (mirrored by the watch app from its sync payload), fetches live
/// departures with the same loader the iOS widgets use, and pre-builds one entry per departure so the
/// complication advances to the following train on its own without a network refresh.
struct NextTrainProvider: TimelineProvider {
    private let loader = GOTransitWidgetDataLoader()

    func placeholder(in context: Context) -> NextTrainEntry {
        entry(from: loader.placeholderSnapshot(), at: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (NextTrainEntry) -> Void) {
        if context.isPreview {
            completion(entry(from: loader.placeholderSnapshot(), at: Date()))
            return
        }
        Task { completion(await currentEntries().first ?? placeholder(in: context)) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextTrainEntry>) -> Void) {
        Task {
            let entries = await currentEntries()
            // Refresh at least every 15 minutes; the watch budgets complication reloads.
            let refresh = Date().addingTimeInterval(15 * 60)
            completion(Timeline(entries: entries, policy: .after(refresh)))
        }
    }

    private func currentEntries() async -> [NextTrainEntry] {
        let snapshot = await loader.loadSnapshot(selection: loader.defaultSelection())
        let now = Date()
        var entries = [entry(from: snapshot, at: now)]
        guard snapshot.lockState == nil else { return entries }

        // After each departure leaves, show the next train.
        for departure in snapshot.departures.prefix(4) where departure.departDate > now {
            entries.append(entry(from: snapshot, at: departure.departDate.addingTimeInterval(60)))
        }
        return entries
    }

    private func entry(from snapshot: WidgetRouteSnapshot, at date: Date) -> NextTrainEntry {
        let upcoming = snapshot.departures
            .filter { $0.departDate > date && $0.status != .cancelled }
        return NextTrainEntry(
            date: date,
            routeFromCode: snapshot.selection.fromStation.stopCode,
            routeToCode: snapshot.selection.toStation.stopCode,
            departures: upcoming,
            timeFormat: loader.timeFormat(),
            isLocked: snapshot.lockState != nil,
            message: snapshot.errorMessage
        )
    }
}
