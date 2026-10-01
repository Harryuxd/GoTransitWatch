//
//  NetworkMonitor.swift
//  Go Transit-Tracker
//
//  Monitors real-time network path status via Network framework (NWPathMonitor).
//

import Foundation
import Network
import Combine

@MainActor
final class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()

    @Published private(set) var isConnected: Bool = true
    @Published private(set) var isExpensive: Bool = false
    @Published private(set) var isConstrained: Bool = false

    #if DEBUG
    @Published var debugSimulateOffline: Bool = false {
        didSet {
            updateEffectiveConnection()
        }
    }
    #endif

    private let monitor: NWPathMonitor
    private let queue = DispatchQueue(label: "com.harryuxd.gotransittracker.networkmonitor", qos: .utility)
    private var rawPathStatus: NWPath.Status = .satisfied

    private init() {
        self.monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.rawPathStatus = path.status
                self.isExpensive = path.isExpensive
                self.isConstrained = path.isConstrained
                self.updateEffectiveConnection()
            }
        }
        monitor.start(queue: queue)
    }

    private func updateEffectiveConnection() {
        #if DEBUG
        if debugSimulateOffline {
            if isConnected {
                isConnected = false
            }
            return
        }
        #endif

        let satisfied = (rawPathStatus == .satisfied)
        if isConnected != satisfied {
            isConnected = satisfied
        }
    }

    deinit {
        monitor.cancel()
    }
}
