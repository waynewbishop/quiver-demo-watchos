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

import HealthKit
import MapKit
import SwiftUI

/// Shows two workouts on one map and compares the measurements each workout recorded.
struct RunComparisonView: View {
    let workout: HKWorkout
    let library: RunLibrary
    let metric: Bool
    let route: [CLLocation]
    let effort: RunEffortRecord?

    @State private var selected: HKWorkout?
    @State private var comparisonRoute: [CLLocation] = []
    @State private var transfer = RunEffortTransfer.shared

    private var candidates: [HKWorkout] {
        library.workouts.filter { $0.uuid != workout.uuid && $0.startDate < workout.startDate }
    }

    var body: some View {
        List {
            Section {
                ForEach(candidates, id: \.uuid) { candidate in
                    Button {
                        comparisonRoute = []
                        selected = candidate
                    } label: {
                        HStack {
                            Text(candidate.startDate.formatted(date: .abbreviated, time: .shortened))
                            Spacer()
                            if selected?.uuid == candidate.uuid {
                                Image(systemName: "checkmark").accessibilityLabel("Selected")
                            }
                        }
                    }
                }
            } header: {
                Text("Choose an Earlier Run")
            }
            if let selected {
                comparison(to: selected)
            }
        }
        .navigationTitle("Compare Runs")
        .task(id: selected?.uuid) {
            guard let selected else { return }
            let points = (try? await library.locations(for: selected)) ?? []
            guard !Task.isCancelled else { return }
            comparisonRoute = points
        }
    }

    @ViewBuilder private func comparison(to previous: HKWorkout) -> some View {
        if route.count > 1 && comparisonRoute.count > 1 {
            Section("Routes") {
                Map {
                    MapPolyline(coordinates: route.map(\.coordinate)).stroke(.blue, lineWidth: 4)
                    MapPolyline(coordinates: comparisonRoute.map(\.coordinate))
                        .stroke(.orange, style: StrokeStyle(lineWidth: 3, dash: [6, 4]))
                }
                .id(previous.uuid)
                .frame(height: 220)
                HStack {
                    Label("Current", systemImage: "line.diagonal").foregroundStyle(.blue)
                    Spacer()
                    Label("Earlier", systemImage: "line.diagonal").foregroundStyle(.orange)
                }
                .font(.caption)
            }
        }
        Section("Run Metrics") {
            comparisonRow("Workout", current: "Current", earlier: "Earlier")
            comparisonRow("Time", current: duration(workout.duration), earlier: duration(previous.duration))
            comparisonRow("Average Pace", current: pace(workout), earlier: pace(previous))
            comparisonRow("Average Heart Rate", current: heartRate(workout), earlier: heartRate(previous))
            comparisonRow("TES", current: score(workout), earlier: score(previous))
        }
    }

    private func comparisonRow(_ title: String, current: String, earlier: String) -> some View {
        Grid(horizontalSpacing: 8) {
            GridRow {
                Text(title).frame(maxWidth: .infinity, alignment: .leading)
                Text(current).frame(minWidth: 72, alignment: .trailing)
                Text(earlier).frame(minWidth: 72, alignment: .trailing)
            }
        }
        .font(.subheadline)
        .monospacedDigit()
    }

    private func duration(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .hourMinuteSecond))
    }

    private func pace(_ run: HKWorkout) -> String {
        let meters = run.totalDistance?.doubleValue(for: .meter()) ?? 0
        guard meters > 0 else { return "—" }
        let paceSeconds = run.duration / meters * (metric ? 1000 : 1609.344)
        return Duration.seconds(paceSeconds).formatted(.time(pattern: .minuteSecond))
            + (metric ? " /km" : " /mi")
    }

    private func heartRate(_ run: HKWorkout) -> String {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRate),
              let average = run.statistics(for: type)?.averageQuantity() else { return "—" }
        let beats = average.doubleValue(for: .count().unitDivided(by: .minute()))
        return beats.formatted(.number.precision(.fractionLength(0))) + " bpm"
    }

    private func score(_ run: HKWorkout) -> String {
        _ = transfer.revision
        if run.uuid == workout.uuid, let effort {
            let label = RunEffortRecord.workoutIdentifier(in: run.metadata) == nil ? " est." : ""
            return effort.score.formatted(.number.precision(.fractionLength(0))) + label
        }
        if let identifier = RunEffortRecord.workoutIdentifier(in: run.metadata),
           let record = transfer.record(for: identifier) {
            return record.score.formatted(.number.precision(.fractionLength(0)))
        }
        guard let estimate = library.estimatedScores[run.uuid] else { return "—" }
        return estimate.formatted(.number.precision(.fractionLength(0))) + " est."
    }
}
