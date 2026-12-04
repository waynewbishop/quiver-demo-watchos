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
import SwiftUI

struct RunLibraryView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var library = RunLibrary()
    @State private var transfer = RunEffortTransfer.shared
    @State private var pairedWeeklyScores: [UUID: Double] = [:]
    @AppStorage("healthAccessRequested") private var healthAccessRequested = false
    @AppStorage("distanceUnits") private var metric = Locale.current.measurementSystem == .metric

    var body: some View {
        TabView {
            Tab("Today", systemImage: "figure.run") {
                NavigationStack {
                    List {
                        if let latest = library.workouts.first {
                            weeklySummary
                            Section("Latest Run") { runLink(latest) }
                        } else {
                            libraryStatus
                        }
                        Section("Settings") {
                            Toggle("Kilometers", isOn: $metric)
                            NavigationLink("About TES") { EffortGuideView() }
                            if healthAccessRequested {
                                Button("Connect to Health") {
                                    Task { await library.refresh(requestAccess: true) }
                                }
                            }
                        }
                    }
                    .navigationTitle("TES Demo")
                    .task(id: weeklyRuns.map(\.uuid)) { refreshWeeklyScores() }
                    .onChange(of: transfer.revision) { refreshWeeklyScores() }
                    .refreshable { await library.refresh() }
                }
            }
            Tab("Runs", systemImage: "list.bullet") {
                NavigationStack {
                    List {
                        if library.workouts.isEmpty { libraryStatus }
                        ForEach(library.workouts, id: \.uuid) { runLink($0) }
                    }
                    .navigationTitle("Runs")
                    .refreshable { await library.refresh() }
                }
            }
            Tab("Trends", systemImage: "chart.bar.xaxis") {
                NavigationStack {
                    RunTrendsView(library: library, metric: metric)
                        .navigationTitle("Trends")
                }
            }
        }
        .task(id: scenePhase) {
            if scenePhase == .active, healthAccessRequested { await library.refresh() }
        }
    }

    private var weeklyRuns: [HKWorkout] {
        guard let week = Calendar.autoupdatingCurrent.dateInterval(of: .weekOfYear, for: .now) else { return [] }
        return library.workouts.filter { week.contains($0.startDate) }
    }

    private var weeklySummary: some View {
        let runs = weeklyRuns
        let meters = runs.reduce(0.0) { $0 + ($1.totalDistance?.doubleValue(for: .meter()) ?? 0) }
        let gains = runs.compactMap {
            ($0.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter())
        }
        let scores = runs.compactMap { pairedWeeklyScores[$0.uuid] }
        return Section("This Week") {
            LabeledContent("Running Distance", value: Measurement(
                value: meters / (metric ? 1000 : 1609.344), unit: metric ? UnitLength.kilometers : .miles
            ).formatted(.measurement(width: .abbreviated, usage: .asProvided)))
            if !gains.isEmpty {
                LabeledContent("Elevation Gain", value: Measurement(
                    value: gains.reduce(0, +) * (metric ? 1 : 3.28084), unit: metric ? UnitLength.meters : .feet
                ).formatted(.measurement(width: .abbreviated, usage: .asProvided)))
            }
            if !scores.isEmpty {
                LabeledContent("True Effort Score", value: scores.reduce(0, +).formatted(
                    .number.precision(.fractionLength(0))
                ))
                Text("\(scores.count) of \(runs.count) runs scored")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func refreshWeeklyScores() {
        var scores: [UUID: Double] = [:]
        for workout in weeklyRuns {
            guard let identifier = RunEffortRecord.workoutIdentifier(in: workout.metadata),
                  let record = transfer.record(for: identifier) else { continue }
            scores[workout.uuid] = record.score
        }
        pairedWeeklyScores = scores
    }

    @ViewBuilder private var libraryStatus: some View {
        switch library.state {
        case .idle:
            ContentUnavailableView {
                Label("Connect to Health", systemImage: "heart.text.clipboard")
            } description: {
                Text("See your running workouts and available measurements.")
            } actions: {
                Button("Connect to Health") {
                    Task {
                        await library.refresh(requestAccess: true)
                        healthAccessRequested = library.state == .loaded
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        case .loading: ProgressView()
        case .loaded:
            ContentUnavailableView("No Runs Available", systemImage: "figure.run",
                                   description: Text("Record a run or check TES Demo’s access in Health."))
        case .unavailable:
            ContentUnavailableView("Health Unavailable", systemImage: "heart.slash")
        case .failed:
            Button("Retry Health Access") {
                Task {
                    await library.refresh(requestAccess: true)
                    healthAccessRequested = library.state == .loaded
                }
            }
        }
    }

    private func runLink(_ workout: HKWorkout) -> some View {
        NavigationLink {
            RunDetailView(workout: workout, library: library, metric: metric)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(workout.startDate.formatted(date: .abbreviated, time: .shortened))
                    .font(.headline)
                let meters = workout.totalDistance?.doubleValue(for: .meter())
                if let meters {
                    Text(Measurement(value: meters / (metric ? 1000 : 1609.344),
                                     unit: metric ? UnitLength.kilometers : .miles)
                        .formatted(.measurement(width: .abbreviated, usage: .asProvided)))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
