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

import Charts
import MapKit
import HealthKit
import SwiftUI

struct RunDetailView: View {
    let workout: HKWorkout
    let library: RunLibrary
    let metric: Bool

    @State private var transfer = RunEffortTransfer.shared
    @State private var pairedEffort: RunEffortRecord?
    @State private var importedEffort: RunEffortRecord?

    private var effort: RunEffortRecord? { pairedEffort ?? importedEffort }
    @State private var heartRate: [HKQuantitySample] = []
    @State private var speed: [HKQuantitySample] = []
    @State private var selectedDate: Date?
    @State private var measurementError = false
    @State private var locations: [CLLocation] = []

    private struct Reading {
        let date: Date
        let value: Double
    }

    var body: some View {
        List {
            if !locations.isEmpty {
                Section("Route") {
                    Map {
                        MapPolyline(coordinates: locations.map(\.coordinate))
                            .stroke(.blue, lineWidth: 4)
                        if let selectedDate, let point = locations.min(by: {
                            abs($0.timestamp.timeIntervalSince(selectedDate))
                                < abs($1.timestamp.timeIntervalSince(selectedDate))
                        }) {
                            Marker("Selected Point", coordinate: point.coordinate)
                        }
                    }
                    .frame(height: 190)
                }
            }
            Section {
                LabeledContent("Time", value: Duration.seconds(workout.duration)
                    .formatted(.time(pattern: .hourMinuteSecond)))
                if let meters = workout.totalDistance?.doubleValue(for: .meter()) {
                    let distance = meters / (metric ? 1000 : 1609.344)
                    LabeledContent("Distance", value: Measurement(value: distance,
                        unit: metric ? UnitLength.kilometers : .miles)
                        .formatted(.measurement(width: .abbreviated, usage: .asProvided)))
                    if distance > 0 {
                        LabeledContent("Average Pace", value: Duration.seconds(workout.duration / distance)
                            .formatted(.time(pattern: .minuteSecond)) + (metric ? " /km" : " /mi"))
                    }
                }
                LabeledContent("Source", value: workout.sourceRevision.source.name)
            }
            if !speed.isEmpty {
                Section(metric ? "Pace (min/km)" : "Pace (min/mi)") {
                    chart(samples: speed, label: "Pace") { sample in
                        let metersPerSecond = sample.quantity.doubleValue(for: .meter().unitDivided(by: .second()))
                        guard metersPerSecond.isFinite, metersPerSecond > 0 else { return nil }
                        return (metric ? 1000 : 1609.344) / (metersPerSecond * 60)
                    }
                }
            }
            if let effort, effort.samples.contains(where: { $0.expectedHeartRate != nil }) {
                Section("Heart Rate (bpm)") {
                    comparisonChart(effort.samples)
                }
            } else if !heartRate.isEmpty {
                Section("Heart Rate (bpm)") {
                    chart(samples: heartRate, label: "Heart Rate") { sample in
                        sample.quantity.doubleValue(for: .count().unitDivided(by: .minute()))
                    }
                }
            }
            let elevation = locations.compactMap { point in
                point.verticalAccuracy >= 0
                    ? Reading(date: point.timestamp, value: point.altitude * (metric ? 1 : 3.28084))
                    : nil
            }
            if !elevation.isEmpty {
                Section(metric ? "Elevation (m)" : "Elevation (ft)") {
                    chart(readings: elevation, label: "Elevation")
                }
            }
            if let effort {
                Section("True Effort Score") {
                    LabeledContent("Score", value: effort.score.formatted(.number.precision(.fractionLength(0))))
                    LabeledContent("Range", value: ScoreRange(score: effort.score).rawValue)
                    effortChart(effort.samples)
                    if pairedEffort == nil {
                        Text("Estimated from HealthKit measurements using the standard TES model.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } else {
                Section("True Effort Score") {
                    Text(RunEffortRecord.workoutIdentifier(in: workout.metadata) == nil
                         ? "There aren’t enough complete running measurements to score this workout."
                         : "No effort score has arrived from Apple Watch.")
                        .foregroundStyle(.secondary)
                }
            }
            if library.workouts.contains(where: { $0.startDate < workout.startDate }) {
                Section {
                    NavigationLink("Compare with Earlier Run") {
                        RunComparisonView(workout: workout, library: library, metric: metric,
                                          route: locations, effort: effort)
                    }
                }
            }
            if measurementError {
                Text("Some measurements couldn’t be loaded.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(workout.startDate.formatted(date: .abbreviated, time: .omitted))
        .task(id: workout.uuid) { await loadMeasurements() }
        .task(id: transfer.revision) {
            guard let identifier = RunEffortRecord.workoutIdentifier(in: workout.metadata) else { return }
            pairedEffort = transfer.record(for: identifier)
        }
    }

    private func comparisonChart(_ samples: [RunEffortRecord.Sample]) -> some View {
        Chart {
            ForEach(samples.indices, id: \.self) { index in
                let sample = samples[index]
                LineMark(x: .value("Time", sample.date), y: .value("Heart Rate", sample.heartRate))
                    .foregroundStyle(by: .value("Series", "Recorded"))
                if let expected = sample.expectedHeartRate {
                    LineMark(x: .value("Time", sample.date), y: .value("Heart Rate", expected))
                        .foregroundStyle(by: .value("Series", "Expected"))
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                }
            }
            if let selectedDate {
                RuleMark(x: .value("Selected Time", selectedDate)).foregroundStyle(.secondary)
            }
        }
        .chartXScale(domain: workout.startDate...max(workout.endDate, workout.startDate.addingTimeInterval(1)))
        .chartXSelection(value: $selectedDate)
        .frame(height: 155)
    }

    private func effortChart(_ samples: [RunEffortRecord.Sample]) -> some View {
        Chart {
            ForEach(samples.indices, id: \.self) { index in
                let sample = samples[index]
                RectangleMark(
                    xStart: .value("Start", sample.date.addingTimeInterval(-sample.duration)),
                    xEnd: .value("End", sample.date),
                    y: .value("Effort", "Effort")
                )
                .foregroundStyle(by: .value("Effort Category", sample.effort))
            }
            if let selectedDate {
                RuleMark(x: .value("Selected Time", selectedDate)).foregroundStyle(.secondary)
            }
        }
        .chartXScale(domain: workout.startDate...max(workout.endDate, workout.startDate.addingTimeInterval(1)))
        .chartYAxis(.hidden)
        .chartXSelection(value: $selectedDate)
        .frame(height: 85)
    }

    private func loadMeasurements() async {
        measurementError = false
        do { heartRate = try await library.measurements(for: workout, identifier: .heartRate) }
        catch { measurementError = !Task.isCancelled }
        do { speed = try await library.measurements(for: workout, identifier: .runningSpeed) }
        catch { if !Task.isCancelled { measurementError = true } }
        do { locations = try await library.locations(for: workout) }
        catch { if !Task.isCancelled { measurementError = true } }
        guard RunEffortRecord.workoutIdentifier(in: workout.metadata) == nil, !Task.isCancelled else { return }
        do {
            async let stride = library.measurements(for: workout, identifier: .runningStrideLength)
            async let oscillation = library.measurements(for: workout, identifier: .runningVerticalOscillation)
            let inputs = try await ImportedRunScorer.Inputs(
                workout: workout, heartRate: heartRate, speed: speed,
                stride: stride, oscillation: oscillation, locations: locations
            )
            let scoring = Task.detached(priority: .userInitiated) { ImportedRunScorer.score(inputs) }
            importedEffort = await withTaskCancellationHandler {
                await scoring.value
            } onCancel: {
                scoring.cancel()
            }
            if !Task.isCancelled {
                library.updateEstimate(for: workout, record: importedEffort)
            }
        } catch {
            if !Task.isCancelled { measurementError = true }
        }
    }

    private func chart(samples: [HKQuantitySample], label: String,
                       value: (HKQuantitySample) -> Double?) -> some View {
        let readings = samples.compactMap { sample in
            value(sample).map { Reading(date: sample.startDate, value: $0) }
        }
        return chart(readings: readings, label: label)
    }

    private func chart(readings: [Reading], label: String) -> some View {
        Chart {
            ForEach(readings.indices, id: \.self) { index in
                let reading = readings[index]
                LineMark(x: .value("Time", reading.date), y: .value(label, reading.value))
            }
            if let selectedDate {
                RuleMark(x: .value("Selected Time", selectedDate)).foregroundStyle(.secondary)
            }
        }
        .chartXScale(domain: workout.startDate...max(workout.endDate, workout.startDate.addingTimeInterval(1)))
        .chartXSelection(value: $selectedDate)
        .frame(height: 155)
    }
}
