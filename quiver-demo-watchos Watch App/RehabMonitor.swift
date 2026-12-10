// Copyright 2026 Wayne W Bishop. All rights reserved.
//
//
// Licensed under the Apache License, Version 2.0 (the "License"); you may not use this
// file except in compliance with the License. You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software distributed under
// the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF
// ANY KIND, either express or implied. See the License for the specific language governing
// permissions and limitations under the License.

import Foundation

/// Watches cadence, pace and live load during a Rehab run, keeps what the Rehab page shows, and
/// says when the watch should tap or show the load cap alert.
nonisolated struct RehabMonitor: Sendable {
    nonisolated enum CapLevel: Int, Comparable, Identifiable, Sendable {
        case nearly = 1, reached = 2
        var id: Int { rawValue }
        static func < (lhs: CapLevel, rhs: CapLevel) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    nonisolated enum Event: Equatable, Sendable {
        case cadenceOutsideTarget
        case paceCreeping
        case cap(CapLevel)
    }

    nonisolated enum CadenceState: Equatable, Sendable {
        case noTarget, inTarget, close, low, high, walking
    }

    nonisolated struct Status: Equatable, Sendable {
        var cadenceState = CadenceState.noTarget
        /// Average pace over the last 30 seconds of running, in minutes per kilometre.
        var runningPace: Double?
        /// How much faster than the session's typical running pace, in minutes per kilometre, while creeping.
        var paceGain: Double?
        var walking = false
        var loadFraction: Double?
        var minutesToCap: Double?
    }

    /// Seconds beyond the close zone before the watch taps once.
    static let outsideTargetDelay: TimeInterval = 10
    /// A pace gain of 0.25 min/km is about 24 seconds a mile.
    static let creepThreshold = 0.25
    /// Running seconds needed before the session has a typical pace to compare with.
    static let typicalPaceSeconds: TimeInterval = 120
    static let nearlyFraction = 0.9

    let settings: RehabSettings
    private(set) var status = Status()
    private var outsideTargetSince: Date?
    private var tappedThisExcursion = false
    private var lastUpdate: Date?
    /// Running paces from the last minute, oldest first.
    private var recentPaces: [(date: Date, pace: Double)] = []
    /// Running paces older than a minute, kept sorted so the typical pace needs no sort per update.
    private var earlierPaces: [Double] = []
    private var earlierStart: Date?
    private var earlierEnd: Date?
    private var creeping = false
    private var steadySince: Date?
    private var scores: [(date: Date, score: Double)] = []
    private var capLevel: CapLevel?

    init(settings: RehabSettings) {
        self.settings = settings
    }

    /// Matches Quiver's walking gate: under 130 steps a minute and slower than 8 min/km.
    static func isWalking(cadence: Double, pace: Double) -> Bool {
        cadence < 130 && pace > 8
    }

    /// Ends the current cadence excursion after a pause or a missed reading, so time away never counts.
    mutating func breakContinuity() {
        outsideTargetSince = nil
        tappedThisExcursion = false
        lastUpdate = nil
    }

    /// Takes the latest readings and returns anything the watch should do about them.
    mutating func update(at now: Date, cadence: Double?, pace: Double?, score: Double?) -> [Event] {
        guard settings.enabled else { return [] }
        if let lastUpdate, now.timeIntervalSince(lastUpdate) > EffortFrame.Clock.maximumGap {
            breakContinuity()
        }
        lastUpdate = now
        var events: [Event] = []
        let walking = cadence.flatMap { steps in pace.map { Self.isWalking(cadence: steps, pace: $0) } } ?? false
        status.walking = walking

        if let cadence, !walking, let target = settings.cadenceTarget {
            let state: CadenceState = switch RehabSettings.zone(of: cadence, target: target) {
            case .inTarget: .inTarget
            case .close: .close
            case .low: .low
            case .high: .high
            }
            status.cadenceState = state
            // Close to the target counts as on it for the tap, so a step or two off never reads as failing.
            if state == .inTarget || state == .close {
                outsideTargetSince = nil
                tappedThisExcursion = false
            } else {
                let since = outsideTargetSince ?? now
                outsideTargetSince = since
                if !tappedThisExcursion, now.timeIntervalSince(since) >= Self.outsideTargetDelay {
                    tappedThisExcursion = true
                    if settings.cadenceTaps { events.append(.cadenceOutsideTarget) }
                }
            }
        } else {
            status.cadenceState = walking ? .walking : .noTarget
            outsideTargetSince = nil
            tappedThisExcursion = false
        }

        if let pace, cadence != nil, !walking {
            recentPaces.append((now, pace))
        }
        while let oldest = recentPaces.first, now.timeIntervalSince(oldest.date) > 60 {
            recentPaces.removeFirst()
            Self.insertSorted(oldest.pace, into: &earlierPaces)
            earlierStart = earlierStart ?? oldest.date
            earlierEnd = oldest.date
        }
        let recent = recentPaces.filter { now.timeIntervalSince($0.date) <= 30 }.map(\.pace)
        status.runningPace = recent.isEmpty ? nil : recent.reduce(0, +) / Double(recent.count)
        let earlierSeconds = earlierStart.flatMap { start in earlierEnd.map { $0.timeIntervalSince(start) } } ?? 0
        if !walking, let current = status.runningPace, earlierSeconds >= Self.typicalPaceSeconds,
           let typical = Self.median(sorted: earlierPaces), typical - current >= Self.creepThreshold {
            status.paceGain = typical - current
            steadySince = nil
            if !creeping {
                creeping = true
                if settings.driftAlert { events.append(.paceCreeping) }
            }
        } else {
            status.paceGain = nil
            if creeping {
                let since = steadySince ?? now
                steadySince = since
                if now.timeIntervalSince(since) >= 30 {
                    creeping = false
                    steadySince = nil
                }
            }
        }

        if let score, let cap = settings.loadCap, cap > 0 {
            if scores.last.map({ $0.score != score }) ?? true { scores.append((now, score)) }
            scores.removeAll { now.timeIntervalSince($0.date) > 300 }
            let fraction = score / Double(cap)
            status.loadFraction = fraction
            if let first = scores.first, now.timeIntervalSince(first.date) >= 60, score > first.score {
                let perMinute = (score - first.score) / (now.timeIntervalSince(first.date) / 60)
                status.minutesToCap = max(0, (Double(cap) - score) / perMinute)
            } else {
                status.minutesToCap = nil
            }
            let level: CapLevel? = fraction >= 1 ? .reached : fraction >= Self.nearlyFraction ? .nearly : nil
            if let level, capLevel.map({ level > $0 }) ?? true {
                capLevel = level
                events.append(.cap(level))
            }
        }
        return events
    }

    /// Returns the middle value of an already sorted array, or nil when it is empty.
    private static func median(sorted: [Double]) -> Double? {
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    /// Inserts a value into a sorted array at the position that keeps it sorted.
    private static func insertSorted(_ value: Double, into values: inout [Double]) {
        var low = 0
        var high = values.count
        while low < high {
            let middle = (low + high) / 2
            if values[middle] < value { low = middle + 1 } else { high = middle }
        }
        values.insert(value, at: low)
    }
}
