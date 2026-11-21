//
//  DataIssueReport.swift
//  Go Transit-Tracker
//
//  Rider "Report data issue" payload + upload. Reports go to live-activity-server
//  (`POST /api/data-issues`), which forwards them to the team's private Discord.
//

import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

nonisolated enum DataIssueCategory: String, CaseIterable, Identifiable, Sendable {
    // Ranked by likelihood of occurring in real GO Transit operations:
    // 1. Platform / gate changes or unconfirmed tracks (most frequent station-board mismatch)
    // 2. Unreported delays / wrong departure or arrival times / cancellations
    // 3. Live GPS position or stop-spine discrepancies
    // 4. Live Activity, widget or CarPlay showing something the app doesn't
    // 5. Other
    case platform, departureStatus, arrivalStatus
    case missingDelay, wrongTimes, missingCancellation, wronglyCancelled
    case vehicleLocation, stops
    case liveActivity, widget, carPlay
    case other

    var id: String { rawValue }

    func label(isBus: Bool) -> String {
        switch self {
        case .platform: return isBus ? String(localized: "Gate or bay is wrong or missing") : String(localized: "Platform is wrong or missing")
        case .departureStatus: return String(localized: "Departure status is wrong or missing")
        case .arrivalStatus: return String(localized: "Arrival status is wrong or missing")
        case .missingDelay: return String(localized: "Not showing a delay")
        case .wrongTimes: return String(localized: "Departure or arrival time is wrong")
        case .missingCancellation: return String(localized: "Not showing a cancellation")
        case .wronglyCancelled: return String(localized: "Incorrectly showing as cancelled")
        case .vehicleLocation: return isBus ? String(localized: "Bus location is wrong") : String(localized: "Train location is wrong")
        case .stops: return String(localized: "Stops are wrong or missing")
        case .liveActivity: return String(localized: "Live Activity is wrong or stopped updating")
        case .widget: return String(localized: "Widget is wrong or not updating")
        case .carPlay: return String(localized: "CarPlay is wrong or not updating")
        case .other: return String(localized: "Other issue")
        }
    }

    struct Section: Identifiable, Sendable {
        let title: String
        let categories: [DataIssueCategory]
        var id: String { title }
    }

    static func sections(isBus: Bool) -> [Section] {
        [
            Section(title: isBus ? String(localized: "Gate & status") : String(localized: "Platform & status"),
                    categories: [.platform, .departureStatus, .arrivalStatus]),
            Section(title: String(localized: "Delay or cancellation"),
                    categories: [.missingDelay, .wrongTimes, .missingCancellation, .wronglyCancelled]),
            Section(title: String(localized: "Live tracking & stops"), categories: [.vehicleLocation, .stops]),
            Section(title: String(localized: "Live Activity, widgets & CarPlay"), categories: [.liveActivity, .widget, .carPlay]),
        ]
    }

    func sectionTitle(isBus: Bool) -> String {
        Self.sections(isBus: isBus).first { $0.categories.contains(self) }?.title ?? String(localized: "Other")
    }
}

/// Everything the trip detail screen knew when the rider tapped Report — attached as trip.json.
struct DataIssueTripSnapshot: Encodable {
    struct Stop: Encodable {
        let code: String
        let name: String
        let time: String
        let scheduledTime: String?
        let actualTime: String?
        let date: Date
        let passed: Bool
        let isNotStopping: Bool
    }

    struct Coordinate: Encodable {
        let latitude: Double
        let longitude: Double
    }

    let capturedAt: Date
    let mode: String
    let tripNumber: String?
    let lineCode: String?
    let lineName: String?
    let fromCode: String
    let fromName: String
    let toCode: String
    let toName: String
    let listDeparture: Date
    let listArrival: Date
    let scheduledDeparture: Date
    let scheduledArrival: Date
    let shownDeparture: Date
    let shownArrival: Date
    let shownDuration: String
    let shownStatus: String
    let shownStatusDetail: String?
    let listStatus: String
    let listStatusDetail: String?
    let shownPlatform: String?
    let livePlatform: String?
    let schedulePlatform: String?
    let listPlatform: String?
    let likelyPlatform: String?
    let likelyPlatformConfidence: Double?
    let likelyPlatformSampleSize: Int?
    let isLiveReady: Bool
    let liveStatus: String?
    let liveStatusDetail: String?
    let liveDelaySeconds: Int?
    let liveAtStationCode: String?
    let liveIsInMotion: Bool?
    let liveVehicleCoordinate: Coordinate?
    let liveVehicleCourse: Double?
    let liveMapLastUpdated: Date?
    let liveVehicle: ActiveTrain?
    let coachCount: Int?
    let isExpress: Bool
    let loadError: String?
    let stops: [Stop]
    let journeyLegs: [GoViewModel.JourneyLeg]?
    let tripPayload: TripReminderPayload
}

/// What the sheet needs to describe and submit the current trip.
struct DataIssueReportContext: Identifiable {
    let id = UUID()
    let title: String
    let heading: String
    let isBus: Bool
    /// Short label/value pairs shown as fields on the Discord card.
    let summary: [(name: String, value: String)]
    let snapshot: DataIssueTripSnapshot
    /// Email fallback when the report server is unavailable.
    let fallbackMail: SupportMail
}

/// A rider screenshot attached to a report, already downscaled and re-encoded.
struct DataIssueImageAttachment: Identifiable {
    let id = UUID()
    let jpegData: Data
    let preview: UIImage
}

/// Turns picked photos into small JPEGs. Re-encoding from pixels drops EXIF, GPS and
/// camera metadata; the server strips JPEG metadata segments again before Discord.
nonisolated enum DataIssueImageProcessor {
    /// Matches `MAX_IMAGES` in live-activity-server `lib/data-issues.ts`.
    static let maxImages = 4
    /// Server caps each image at 1 MB and all images at 2.5 MB (Vercel's 4.5 MB body limit).
    static let maxBytesPerImage = 600 * 1024
    static let maxTotalBytes = 2_400 * 1024

    private static let attempts: [(maxPixels: Int, quality: Double)] = [
        (1600, 0.75), (1600, 0.6), (1280, 0.6), (1024, 0.5),
    ]

    static func jpeg(from data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        for attempt in attempts {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: attempt.maxPixels,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
                return nil
            }
            CGImageDestinationAddImage(destination, image,
                                       [kCGImageDestinationLossyCompressionQuality: attempt.quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            if output.length <= maxBytesPerImage { return output as Data }
        }
        return nil
    }
}

enum DataIssueReportClient {
    enum Failure: LocalizedError {
        case notConfigured, rateLimited, server, imagesRejected, rejected

        var errorDescription: String? {
            switch self {
            case .notConfigured: return String(localized: "Reporting isn't available in this build.")
            case .rateLimited: return String(localized: "You've sent a lot of reports. Try again in a little while.")
            case .server: return String(localized: "Couldn't send your report. Check your connection and try again.")
            case .imagesRejected: return String(localized: "Your screenshots couldn't be sent. Remove some or send the report without them.")
            case .rejected: return String(localized: "Couldn't send your report. Try again or email us instead.")
            }
        }
    }

    private struct Body: Encodable {
        struct Category: Encodable { let section: String; let label: String }
        struct Field: Encodable { let name: String; let value: String }
        struct App: Encodable { let version: String; let build: String; let os: String; let device: String }
        /// `Data` encodes as base64.
        struct Image: Encodable { let data: Data }

        let reportID: String
        let title: String
        let categories: [Category]
        let details: String
        let summary: [Field]
        let trip: DataIssueTripSnapshot
        let diagnostics: String
        let images: [Image]
        let app: App
    }

    /// Server rejects anything larger; keep the newest part of the log.
    private static let maxDiagnosticsBytes = 480 * 1024
    /// Base64 screenshots take most of Vercel's 4.5 MB request limit, so the log shrinks with them.
    private static let maxDiagnosticsBytesWithImages = 256 * 1024

    /// A report ready to POST. Built once, so diagnostics reflect the moment the rider
    /// reported and a queued retry sends the same `reportID`.
    struct PreparedReport: Sendable {
        let reportID: String
        let body: Data
        let hasImages: Bool
    }

    static func prepare(context: DataIssueReportContext,
                        categories: [DataIssueCategory],
                        details: String,
                        images: [Data] = []) throws -> PreparedReport {
        let images = Array(images.prefix(DataIssueImageProcessor.maxImages))
        guard images.reduce(0, { $0 + $1.count }) <= DataIssueImageProcessor.maxTotalBytes else {
            throw Failure.imagesRejected
        }
        let environment = DiagnosticsContext.current()
        var diagnostics = DiagnosticsStore.shared.exportText(context: environment)
        let diagnosticsLimit = images.isEmpty ? maxDiagnosticsBytes : maxDiagnosticsBytesWithImages
        if diagnostics.utf8.count > diagnosticsLimit {
            diagnostics = String(decoding: diagnostics.utf8.suffix(diagnosticsLimit), as: UTF8.self)
        }
        let reportID = UUID().uuidString
        let body = Body(
            reportID: reportID,
            title: context.title,
            categories: categories.map {
                .init(section: $0.sectionTitle(isBus: context.isBus), label: $0.label(isBus: context.isBus))
            },
            details: String(details.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000)),
            summary: context.summary.map { .init(name: $0.name, value: $0.value) },
            trip: context.snapshot,
            diagnostics: diagnostics,
            images: images.map { .init(data: $0) },
            app: .init(version: environment.appVersion, build: environment.build,
                       os: environment.osVersion, device: environment.deviceModel)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return PreparedReport(reportID: reportID, body: try encoder.encode(body), hasImages: !images.isEmpty)
    }

    /// Sends a prepared report body to the report server.
    static func post(_ body: Data, hasImages: Bool, session: URLSession = .shared) async throws {
        guard let base = LiveActivityPushConfig.baseURL, let secret = LiveActivityPushConfig.sharedSecret else {
            throw Failure.notConfigured
        }
        var request = URLRequest(url: base.appendingPathComponent("api/data-issues"))
        request.httpMethod = "POST"
        request.timeoutInterval = hasImages ? 60 : 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        request.httpBody = body

        let (_, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return
        case 429: throw Failure.rateLimited
        case 400 where hasImages, 413 where hasImages: throw Failure.imagesRejected
        case 400..<500: throw Failure.rejected
        default: throw Failure.server
        }
    }

    /// True for failures that mean "no usable connection right now": worth queueing.
    static func isConnectivityError(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost,
             .cannotFindHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff,
             .callIsActive, .secureConnectionFailed:
            return true
        default:
            return false
        }
    }
}
