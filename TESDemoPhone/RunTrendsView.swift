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
import HealthKit
import SwiftUI

struct RunTrendsView: View {
    let library: RunLibrary
    let metric: Bool

    @State private var transfer = RunEffortTransfer.shared
    @State private var pairedScores: [UUID: Double] = [:]
    @State private var selectedWeek: Date?

    private struct Week {
        let date: Date
        let meters: Double
        let elevation: Double?
        let score: Double?
        let scoredCount: Int
        let runCount: Int
    }

    private var weekStarts: [Date] {
        let calendar = Calendar.autoupdatingCurrent
        let today = Date.now
        return (0..<8).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .weekOfYear, value: -offset, to: today) else { return nil }
            return calendar.dateInterval(of: .weekOfYear, for: day)?.start
        }
    }

    private var weeks: [Week] {
        let calendar = Calendar.autoupdatingCurrent
        let groups = Dictionary(grouping: library.workouts) {
            calendar.dateInterval(of: .weekOfYear, for: $0.startDate)?.start ?? $0.startDate
        }
        return weekStarts.map { week in
            let runs = groups[week, default: []]
            let meters = runs.reduce(0.0) { $0 + ($1.totalDistance?.doubleValue(for: .meter()) ?? 0) }
            let elevation = runs.compactMap {
                ($0.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter())
            }
            let scores = runs.compactMap { pairedScores[$0.uuid] }
            return Week(date: week, meters: meters, elevation: elevation.isEmpty ? nil : elevation.reduce(0, +),
                        score: scores.isEmpty ? nil : scores.reduce(0, +),
                        scoredCount: scores.count, runCount: runs.count)
        }
    }

    var body: some View {
        if library.workouts.isEmpty {
            ContentUnavailableView("No Run Trends", systemImage: "chart.bar.xaxis")
        } else {
            let weeks = weeks
            let focused = selectedWeek.flatMap {
                Calendar.autoupdatingCurrent.dateInterval(of: .weekOfYear, for: $0)?.start
            } ?? weeks.last?.date
            List {
                Section(metric ? "Weekly Distance (km)" : "Weekly Distance (mi)") {
                    weeklyChart(weeks, label: "Distance") { $0.meters / (metric ? 1000 : 1609.344) }
                }
                if weeks.contains(where: { $0.elevation != nil }) {
                    Section(metric ? "Weekly Elevation Gain (m)" : "Weekly Elevation Gain (ft)") {
                        weeklyChart(weeks, label: "Elevation Gain") {
                            $0.elevation.map { $0 * (metric ? 1 : 3.28084) }
                        }
                    }
                }
                Section("Weekly True Effort Score") {
                    if weeks.contains(where: { $0.score != nil }) {
                        weeklyChart(weeks, label: "TES") { $0.score }
                    }
                    if let week = weeks.first(where: { $0.date == focused }) {
                        LabeledContent(week.date.formatted(date: .abbreviated, time: .omitted)) {
                            Text("\(week.scoredCount) of \(week.runCount) runs scored")
                        }
                    }
                    Text("Totals include synced Watch scores. Imported estimates use the standard TES model and appear in individual run details.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .task(id: library.workouts.map(\.uuid)) { updatePairedScores() }
            .onChange(of: transfer.revision) { updatePairedScores() }
        }
    }

    private func weeklyChart(_ weeks: [Week], label: String, value: (Week) -> Double?) -> some View {
        let points = weeks.map { (date: $0.date, value: value($0)) }
        return Chart(points, id: \.date) { point in
            if let value = point.value {
                BarMark(x: .value("Week", point.date, unit: .weekOfYear), y: .value(label, value))
            }
            if let selectedWeek, point.date == Calendar.autoupdatingCurrent.dateInterval(
                of: .weekOfYear, for: selectedWeek
            )?.start {
                RuleMark(x: .value("Selected Week", point.date, unit: .weekOfYear))
                    .foregroundStyle(.secondary)
            }
        }
        .chartXSelection(value: $selectedWeek)
        .frame(height: 180)
    }

    private func updatePairedScores() {
        guard let first = weekStarts.first else { return }
        var scores: [UUID: Double] = [:]
        for workout in library.workouts where workout.startDate >= first {
            guard let identifier = RunEffortRecord.workoutIdentifier(in: workout.metadata),
                  let record = transfer.record(for: identifier) else { continue }
            scores[workout.uuid] = record.score
        }
        pairedScores = scores
    }
}
