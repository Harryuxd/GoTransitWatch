//
//  PlaceTripPlanner.swift
//  Go Transit-Tracker
//
//  Picks the GO stops for a trip that starts or ends at a place, by how good the whole
//  trip is: getting to the stop, riding, changing and getting there. The nearest stop is
//  often a local bus when a station with a direct train is a short ride away.
//

import CoreLocation
import Foundation

/// Getting between a place and a GO stop.
nonisolated struct PlaceAccess: Equatable, Sendable {
    enum Mode: Sendable { case walk, ride }
    let mode: Mode
    var minutes: Int

    /// About a 25 minute walk; beyond this riders need a lift, a bike or local transit.
    static let maxWalk: Double = 1500

    init(distance metres: Double) {
        // Streets are about 1.3 times the straight line.
        if metres <= Self.maxWalk {
            mode = .walk
            minutes = max(1, Int((metres * 1.3 / 80).rounded(.up)))
        } else {
            mode = .ride
            minutes = 3 + Int((metres * 1.35 / 600).rounded(.up))
        }
    }
}

nonisolated enum PlaceTripPlanner {
    struct Candidate: Sendable, Equatable {
        let code: String
        /// Zero for a stop the rider chose.
        let access: PlaceAccess?
        var minutes: Int { access?.minutes ?? 0 }
    }

    struct Pair: Equatable, Sendable {
        let from: String
        let to: String
    }

    /// The best pair and its trips in the planning window, so the search can show
    /// them at once instead of planning the same pair again.
    struct Plan: Sendable {
        let pair: Pair
        let trips: [GoViewModel.GoTrip]
        let serviceDay: Date
    }

    /// Stops worth considering: those on foot, then stations and terminals by road.
    static func candidates(from stops: [PlaceStop]) -> [PlaceStop] {
        let walkable = stops.filter { $0.distance <= PlaceAccess.maxWalk }.prefix(6)
        let hubs = stops.filter { $0.entry.isHub && $0.distance <= 15_000 }.prefix(5)
        let rail = stops.filter { $0.entry.kind.isRail && $0.distance <= 20_000 }.prefix(3)
        var seen = Set<String>()
        return (Array(rail) + Array(walkable) + Array(hubs) + Array(stops.prefix(1))).filter { seen.insert($0.entry.code).inserted }
    }

    /// Minutes of trouble, not just time: changes and lifts count for more than they take.
    static func cost(_ journey: (departure: Double, arrival: Double, transfers: Int),
                     from: Candidate, to: Candidate, base: Double, arriveBy: Bool) -> Double? {
        let start = journey.departure - Double(from.minutes) * 60
        let end = journey.arrival + Double(to.minutes) * 60
        guard arriveBy ? end <= base : start >= base else { return nil }
        // Waiting at home, or being early, is far better than sitting on a longer trip.
        let idle = arriveBy ? base - end : start - base
        var cost = ((end - start) + idle * 0.35) / 60 + Double(journey.transfers) * 10
        // Driving further has to earn it: each minute in the car counts twice.
        if from.access?.mode == .ride { cost += 6 + Double(from.minutes) }
        // There's rarely a car waiting at the other end.
        if to.access?.mode == .ride { cost += 25 }
        return cost
    }

    /// The pair whose next few trips are best overall, with those trips.
    static func plan(in network: RaptorPlanner.Network, from: [Candidate], to: [Candidate],
                     at base: Date, arriveBy: Bool) -> Plan? {
        guard let found = bestJourneys(in: network, from: from, to: to, at: base, arriveBy: arriveBy) else { return nil }
        return Plan(pair: found.pair, trips: RaptorPlanner.trips(found.journeys, in: network),
                    serviceDay: Calendar.current.startOfDay(for: network.serviceDayStart))
    }

    /// The pair whose next few trips are best overall.
    static func best(in network: RaptorPlanner.Network, from: [Candidate], to: [Candidate],
                     at base: Date, arriveBy: Bool) -> Pair? {
        bestJourneys(in: network, from: from, to: to, at: base, arriveBy: arriveBy)?.pair
    }

    private static func bestJourneys(in network: RaptorPlanner.Network, from: [Candidate], to: [Candidate],
                                     at base: Date, arriveBy: Bool) -> (pair: Pair, journeys: [RaptorPlanner.Journey])? {
        let zero = base.timeIntervalSince(network.serviceDayStart)
        let window = 4.0 * 3600
        let earliest = Int32(clamping: Int(arriveBy ? zero - window : zero))
        let latest = Int32(clamping: Int(arriveBy ? zero : zero + window))
        var best: (pair: Pair, cost: Double, journeys: [RaptorPlanner.Journey])?
        for origin in from {
            let origins = network.stopGroup(for: key(origin.code, in: network))
            for target in to where target.code != origin.code {
                let targets = network.stopGroup(for: key(target.code, in: network))
                guard origins.isDisjoint(with: targets) else { continue }
                let journeys = RaptorPlanner.journeys(in: network, from: origins, to: targets, earliest: earliest, latest: latest)
                let costs = journeys
                    .compactMap {
                        cost((Double($0.departure), Double($0.arrival), $0.transfers), from: origin, to: target, base: zero, arriveBy: arriveBy)
                    }
                    .sorted().prefix(3)
                guard let last = costs.last else { continue }
                // Mostly the next trip; missing it matters a little.
                let padded = Array(costs) + Array(repeating: last + 60, count: 3 - costs.count)
                let total = padded[0] * 0.7 + padded[1] * 0.2 + padded[2] * 0.1
                // A station and its bus bays cost the same: keep the first, the station.
                if best == nil || total < best!.cost - 0.01 { best = (Pair(from: origin.code, to: target.code), total, journeys) }
            }
        }
        return best.map { ($0.pair, $0.journeys) }
    }

    /// One stop and the best trip from (or to) it.
    struct Ranked: Identifiable, Sendable {
        let stop: PlaceStop
        let access: PlaceAccess
        let rideMinutes: Int
        let transfers: Int
        let cost: Double
        var id: String { stop.id }
    }

    /// Every worthwhile stop, best whole trip first. A station and its bus bays appear once.
    static func ranked(in network: RaptorPlanner.Network, options: [(stop: PlaceStop, code: String)], other: Candidate,
                       isFrom: Bool, at base: Date, arriveBy: Bool) -> [Ranked] {
        let zero = base.timeIntervalSince(network.serviceDayStart)
        let window = 4.0 * 3600
        let earliest = Int32(clamping: Int(arriveBy ? zero - window : zero))
        let latest = Int32(clamping: Int(arriveBy ? zero : zero + window))
        let otherGroup = network.stopGroup(for: key(other.code, in: network))
        var seen = Set<Set<String>>()
        var found: [Ranked] = []
        for option in options {
            let group = network.stopGroup(for: key(option.code, in: network))
            guard group.isDisjoint(with: otherGroup), seen.insert(group).inserted else { continue }
            let access = PlaceAccess(distance: option.stop.distance)
            let mine = Candidate(code: option.code, access: access)
            let best = RaptorPlanner.journeys(in: network, from: isFrom ? group : otherGroup, to: isFrom ? otherGroup : group,
                                              earliest: earliest, latest: latest)
                .compactMap { journey -> (cost: Double, journey: RaptorPlanner.Journey)? in
                    cost((Double(journey.departure), Double(journey.arrival), journey.transfers),
                         from: isFrom ? mine : other, to: isFrom ? other : mine, base: zero, arriveBy: arriveBy).map { ($0, journey) }
                }
                .min { $0.cost < $1.cost }
            guard let best else { continue }
            found.append(Ranked(stop: option.stop, access: access, rideMinutes: Int(best.journey.arrival - best.journey.departure) / 60,
                                transfers: best.journey.transfers, cost: best.cost))
        }
        let sorted = found.sorted { $0.cost < $1.cost }
        guard let top = sorted.first else { return [] }
        return sorted.filter { $0.cost <= top.cost + 60 }
    }

    static func ranked(options: [(stop: PlaceStop, code: String)], other: Candidate, isFrom: Bool,
                       time: SearchTripTime, now: Date = Date()) async -> [Ranked] {
        var arriveBy = false
        if case .arriveBy = time { arriveBy = true }
        let base = time.date ?? now
        if let network = try? await GOBusGTFSSchedule.shared.raptorNetwork(on: time.serviceDay(now: now)) {
            let result = await Task.detached(priority: .userInitiated) {
                ranked(in: network, options: options, other: other, isFrom: isFrom, at: base, arriveBy: arriveBy)
            }.value
            if !result.isEmpty { return result }
        }
        let day = Calendar.current.startOfDay(for: base)
        guard let six = Calendar.current.date(byAdding: .hour, value: 6, to: day),
              let morning = base < six ? six : Calendar.current.date(byAdding: .day, value: 1, to: six),
              let network = try? await GOBusGTFSSchedule.shared.raptorNetwork(on: morning) else { return [] }
        return await Task.detached(priority: .userInitiated) {
            ranked(in: network, options: options, other: other, isFrom: isFrom, at: morning, arriveBy: false)
        }.value
    }

    private static func key(_ code: String, in network: RaptorPlanner.Network) -> String {
        if network.stopIndex[code] != nil { return code }
        return Int(code).map { String(format: "%05d", $0) } ?? code
    }

    /// Plans at the chosen time; when nothing runs then, at 6 the next morning.
    static func best(from: [Candidate], to: [Candidate], time: SearchTripTime, now: Date = Date()) async -> Plan? {
        var arriveBy = false
        if case .arriveBy = time { arriveBy = true }
        let base = time.date ?? now
        if let network = try? await GOBusGTFSSchedule.shared.raptorNetwork(on: time.serviceDay(now: now)) {
            let found = await Task.detached(priority: .userInitiated) { plan(in: network, from: from, to: to, at: base, arriveBy: arriveBy) }.value
            if let found { return found }
        }
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: base)
        guard let six = calendar.date(byAdding: .hour, value: 6, to: day),
              let morning = base < six ? six : calendar.date(byAdding: .day, value: 1, to: six),
              let network = try? await GOBusGTFSSchedule.shared.raptorNetwork(on: morning) else { return nil }
        return await Task.detached(priority: .userInitiated) { plan(in: network, from: from, to: to, at: morning, arriveBy: false) }.value
    }
}

/// Trips the place planner already found for a pair, handed to the search that
/// follows so its first rows need no second RAPTOR run. Kept briefly, used once.
@MainActor
enum PlannedTripSeeds {
    private static var seeds: [String: (trips: [GoViewModel.GoTrip], storedAt: Date)] = [:]
    private static let lifetime: TimeInterval = 120

    private static func key(_ from: String, _ to: String, _ day: Date) -> String {
        "\(GOStation.scheduleStopCode(for: from))|\(GOStation.scheduleStopCode(for: to))|\(Int(Calendar.current.startOfDay(for: day).timeIntervalSince1970))"
    }

    static func store(_ plan: PlaceTripPlanner.Plan) {
        seeds = seeds.filter { Date().timeIntervalSince($0.value.storedAt) < lifetime }
        seeds[key(plan.pair.from, plan.pair.to, plan.serviceDay)] = (plan.trips, Date())
    }

    static func take(from: String, to: String, serviceDay: Date) -> [GoViewModel.GoTrip]? {
        let key = key(from, to, serviceDay)
        guard let seed = seeds.removeValue(forKey: key), Date().timeIntervalSince(seed.storedAt) < lifetime else { return nil }
        return seed.trips
    }
}
