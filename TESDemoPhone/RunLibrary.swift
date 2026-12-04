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
import Observation

@MainActor @Observable
final class RunLibrary {
    enum State: Equatable {
        case idle, loading, loaded, unavailable, failed
    }

    private(set) var state = State.idle
    private(set) var workouts: [HKWorkout] = []
    private(set) var estimatedScores: [UUID: Double]
    private static let estimatesKey = "estimatedScoresTES1.6.0"

    @ObservationIgnored private let store = HKHealthStore()

    init() {
        let data = UserDefaults.standard.data(forKey: Self.estimatesKey)
        estimatedScores = data.flatMap { try? PropertyListDecoder().decode([UUID: Double].self, from: $0) } ?? [:]
    }

    /// Requests read access as needed and refreshes the list of running workouts.
    func refresh(requestAccess: Bool = false) async {
        guard state != .loading else { return }
        guard HKHealthStore.isHealthDataAvailable() else {
            state = .unavailable
            return
        }
        state = .loading
        do {
            if requestAccess {
                var types: Set<HKObjectType> = [HKWorkoutType.workoutType(), HKSeriesType.workoutRoute()]
                for identifier: HKQuantityTypeIdentifier in [.heartRate, .runningSpeed, .runningStrideLength, .runningVerticalOscillation] {
                    if let type = HKQuantityType.quantityType(forIdentifier: identifier) { types.insert(type) }
                }
                try await store.requestAuthorization(toShare: [], read: types)
            }
            let running = HKQuery.predicateForWorkouts(with: .running)
            let query = HKSampleQueryDescriptor(
                predicates: [.workout(running)],
                sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
            )
            workouts = try await query.result(for: store)
            state = .loaded
        } catch {
            state = .failed
        }
    }

    /// Keeps the estimate from a reviewed workout available for trends.
    func updateEstimate(for workout: HKWorkout, score: Double?) {
        estimatedScores[workout.uuid] = score
        if let data = try? PropertyListEncoder().encode(estimatedScores) {
            UserDefaults.standard.set(data, forKey: Self.estimatesKey)
        }
    }

    /// Loads the route locations HealthKit associates with the workout.
    func locations(for workout: HKWorkout) async throws -> [CLLocation] {
        let query = HKSampleQueryDescriptor(
            predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        var locations: [CLLocation] = []
        for route in try await query.result(for: store) {
            for try await point in HKWorkoutRouteQueryDescriptor(route).results(for: store) {
                locations.append(point)
            }
        }
        return locations.sorted { $0.timestamp < $1.timestamp }
    }

    /// Loads measurements associated with the selected workout.
    func measurements(for workout: HKWorkout, identifier: HKQuantityTypeIdentifier) async throws -> [HKQuantitySample] {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return [] }
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForObjects(from: workout))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await query.result(for: store)
    }
}
