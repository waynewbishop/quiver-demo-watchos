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

import CoreLocation
import Foundation
import HealthKit
import Quiver

/// Reconstructs complete TES frames from HealthKit samples associated with one workout.
nonisolated enum ImportedRunScorer {
    struct Inputs: Sendable {
        let workout: HKWorkout
        let heartRate: [HKQuantitySample]
        let speed: [HKQuantitySample]
        let stride: [HKQuantitySample]
        let oscillation: [HKQuantitySample]
        let locations: [CLLocation]
    }

    private struct Channel {
        let samples: [HKQuantitySample]
        let unit: HKUnit
        var next = 0
        var last: HKQuantitySample?

        /// Advances once through the sorted stream, rejecting stale or invalid values.
        mutating func value(at date: Date, within age: TimeInterval) -> Double? {
            while next < samples.count, samples[next].startDate <= date {
                last = samples[next]
                next += 1
            }
            guard let last, date.timeIntervalSince(last.endDate) <= age else { return nil }
            let value = last.quantity.doubleValue(for: unit)
            return value.isFinite && value > 0 ? value : nil
        }
    }

    static func score(_ inputs: Inputs) -> RunEffortRecord? {
        let workout = inputs.workout
        guard workout.duration >= 60, !inputs.heartRate.isEmpty, !inputs.speed.isEmpty,
              !inputs.stride.isEmpty, !inputs.oscillation.isEmpty else { return nil }
        let indoor = workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool == true
        guard indoor || !inputs.locations.isEmpty else { return nil }

        var heart = Channel(samples: inputs.heartRate, unit: .count().unitDivided(by: .minute()))
        var speed = Channel(samples: inputs.speed, unit: .meter().unitDivided(by: .second()))
        var stride = Channel(samples: inputs.stride, unit: .meter())
        var oscillation = Channel(samples: inputs.oscillation, unit: .meterUnit(with: .centi))
        let route = inputs.locations.filter {
            (0...20).contains($0.horizontalAccuracy) && (0...15).contains($0.verticalAccuracy)
                && $0.altitude.isFinite
        }

        // Imported runs use the bundled classifier. Their measurements do not train the watch baseline.
        var model = TrueEffortScore()
        model.location = indoor ? .indoor : .outdoor
        var samples: [RunEffortRecord.Sample] = []
        var routeEnd = 0
        let events = (workout.workoutEvents ?? []).filter {
            $0.type == .pause || $0.type == .resume || $0.type == .motionPaused || $0.type == .motionResumed
        }.sorted { $0.dateInterval.start < $1.dateInterval.start }
        var nextEvent = 0
        var paused = false
        var previous: Date?
        var date = workout.startDate
        while date <= workout.endDate {
            if Task.isCancelled { return nil }
            defer { date = date.addingTimeInterval(2) }
            while nextEvent < events.count, events[nextEvent].dateInterval.start <= date {
                let type = events[nextEvent].type
                paused = type == .pause || type == .motionPaused
                previous = nil
                nextEvent += 1
            }
            guard !paused else { continue }
            let terrain = indoor ? (grade: TrueEffortScore.indoorGrade, altitude: 0.0)
                : terrain(at: date, along: route, next: &routeEnd)
            guard let terrain, let beats = heart.value(at: date, within: 12),
                  let velocity = speed.value(at: date, within: 6), velocity > 0.4,
                  let stepLength = stride.value(at: date, within: 8),
                  let bounce = oscillation.value(at: date, within: 8) else {
                previous = nil
                continue
            }
            let cadence = 60 * velocity / stepLength
            guard cadence.isFinite, cadence > 0 else {
                previous = nil
                continue
            }
            if previous == nil, model.sampleCount > 0 {
                model.pause()
                model.resume()
            }
            model.record(heartRate: beats, pace: 1000 / (60 * velocity), cadence: cadence,
                         grade: terrain.grade, verticalOscillation: bounce, altitude: terrain.altitude, at: date)
            if let previous, let effort = model.currentEffort {
                samples.append(RunEffortRecord.Sample(
                    date: date, duration: date.timeIntervalSince(previous), effort: effort.label,
                    grade: terrain.grade, heartRate: beats, expectedHeartRate: nil
                ))
            }
            previous = date
        }
        guard model.timerTime >= 60,
              model.timerTime <= workout.duration + 2,
              let result = model.finalize() else { return nil }
        return RunEffortRecord(identifier: workout.uuid, version: "1.6.0", score: result.adjusted, samples: samples)
    }

    private static func terrain(at date: Date, along route: [CLLocation],
                                next: inout Int) -> (grade: Double, altitude: Double)? {
        while next < route.count, route[next].timestamp <= date { next += 1 }
        let earliest = route[..<next].lastIndex { date.timeIntervalSince($0.timestamp) > 52 }
        let start = earliest.map { $0 + 1 } ?? 0
        return RouteGrade.estimate(at: date, along: route[start..<next])
    }
}
