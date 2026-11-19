//
//  DataIssueOutbox.swift
//  Go Transit-Tracker
//
//  Data issue reports sent with no connection (common on a moving train) wait here
//  and go out when the network comes back, on launch, or when the app returns to the
//  foreground. Each report is stored already encoded, so it keeps the diagnostics and
//  reportID from the moment the rider sent it.
//

import Combine
import Foundation

@MainActor
final class DataIssueOutbox {
    static let shared = DataIssueOutbox()

    /// Oldest reports are dropped past this many.
    static let maxQueued = 10
    /// Reports older than this are no longer useful for investigating a live trip.
    static let maxAge: TimeInterval = 7 * 24 * 60 * 60

    typealias Poster = (_ body: Data, _ hasImages: Bool) async throws -> Void

    private let directory: URL
    private let fileManager: FileManager
    private let post: Poster
    private let now: () -> Date
    private var isFlushing = false
    private var connectivity: AnyCancellable?

    init(directory: URL? = nil,
         fileManager: FileManager = .default,
         now: @escaping () -> Date = Date.init,
         post: @escaping Poster = { body, hasImages in
             try await DataIssueReportClient.post(body, hasImages: hasImages)
         }) {
        self.fileManager = fileManager
        self.directory = directory ?? fileManager
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DataIssueOutbox", isDirectory: true)
        self.now = now
        self.post = post
    }

    /// Starts flushing whenever the network comes back. Call once at launch.
    func startMonitoring() {
        guard connectivity == nil else { return }
        connectivity = NetworkMonitor.shared.$isConnected
            .removeDuplicates()
            .filter { $0 }
            .sink { [weak self] _ in
                Task { await self?.flush() }
            }
    }

    var pendingCount: Int { pendingFiles().count }

    func enqueue(_ report: DataIssueReportClient.PreparedReport) {
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = Self.fileName(reportID: report.reportID, hasImages: report.hasImages)
            try report.body.write(to: directory.appendingPathComponent(file), options: .atomic)
            DiagLog.api("Data issue report \(report.reportID) queued offline")
        } catch {
            DiagLog.api("Data issue report \(report.reportID) couldn't be queued: \(error.localizedDescription)")
        }
        prune()
    }

    /// Sends queued reports oldest first. Stops at the first connectivity error or
    /// rate limit and keeps what's left for next time.
    func flush() async {
        guard !isFlushing else { return }
        isFlushing = true
        defer { isFlushing = false }
        prune()
        for file in pendingFiles() {
            guard let body = try? Data(contentsOf: file) else {
                try? fileManager.removeItem(at: file)
                continue
            }
            let hasImages = file.lastPathComponent.hasSuffix(Self.imagesSuffix)
            do {
                try await post(body, hasImages)
                try? fileManager.removeItem(at: file)
            } catch DataIssueReportClient.Failure.imagesRejected {
                // Screenshots were too big for the server: send the report without them.
                if let stripped = Self.strippingImages(from: body), (try? await post(stripped, false)) != nil {
                    try? fileManager.removeItem(at: file)
                } else {
                    return
                }
            } catch DataIssueReportClient.Failure.rejected, DataIssueReportClient.Failure.notConfigured {
                // The server will never accept this one; don't retry it forever.
                DiagLog.api("Queued data issue report \(file.lastPathComponent) rejected; dropped")
                try? fileManager.removeItem(at: file)
            } catch {
                // Offline again, rate limited or a server error: try again later.
                return
            }
        }
    }

    // MARK: - Storage

    private static let imagesSuffix = ".images.json"

    private static func fileName(reportID: String, hasImages: Bool) -> String {
        let safeID = reportID.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        return safeID + (hasImages ? imagesSuffix : ".json")
    }

    /// Queued files, oldest first.
    private func pendingFiles() -> [URL] {
        let files = (try? fileManager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles
        )) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .map { ($0, creationDate(of: $0)) }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    private func creationDate(of file: URL) -> Date {
        (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    }

    /// Drops reports past `maxAge`, then the oldest beyond `maxQueued`.
    private func prune() {
        var files = pendingFiles()
        let cutoff = now().addingTimeInterval(-Self.maxAge)
        files.removeAll { file in
            guard creationDate(of: file) < cutoff else { return false }
            try? fileManager.removeItem(at: file)
            return true
        }
        for file in files.dropLast(Self.maxQueued) {
            try? fileManager.removeItem(at: file)
        }
    }

    static func strippingImages(from body: Data) -> Data? {
        guard var json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
        json["images"] = []
        return try? JSONSerialization.data(withJSONObject: json)
    }
}
