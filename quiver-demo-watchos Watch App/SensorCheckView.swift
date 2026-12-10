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

import SwiftUI

/// Shown as a run begins: which of the sensors TES needs are live, with each one's current reading so
/// the runner can see the watch is really reading them. It closes itself once heart rate, cadence and VO are, after a minute,
/// or on Start Now. Cancel throws the run away. The workout is already recording underneath.
struct SensorCheckView: View {
    let run: RunRecorder
    let done: () -> Void

    private struct Check: Identifiable {
        let name: String
        let reading: String?
        let unit: String
        var id: String { name }
    }

    private var checks: [Check] {
        var list = [Check(name: "Heart rate", reading: run.heartRate.map { "\(Int($0.rounded()))" }, unit: "bpm"),
                    Check(name: "Cadence", reading: run.cadence.map { "\(Int($0.rounded()))" }, unit: "spm"),
                    Check(name: "VO", reading: run.verticalOscillation.map {
                        $0.formatted(.number.precision(.fractionLength(1)))
                    }, unit: "cm")]
        if !run.isIndoor { list.append(Check(name: "GPS", reading: run.grade.map { _ in "Locked" }, unit: "")) }
        return list
    }

    /// Heart rate, cadence and VO are enough to close the sheet. GPS can finish locking while the runner
    /// sees the workout, where the Pace page shows "Finding GPS" until it does.
    private var allReady: Bool { checks.filter { $0.name != "GPS" }.allSatisfy { $0.reading != nil } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Starting run").font(.title3.weight(.bold))
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(checks) { check in
                        HStack(spacing: 6) {
                            Text(check.name).font(.footnote).foregroundStyle(.secondary)
                            Spacer(minLength: 4)
                            if let reading = check.reading {
                                Text("\(Text(reading).font(.headline))\(Text(check.unit.isEmpty ? "" : " " + check.unit).font(.caption2).foregroundStyle(.secondary))")
                                    .monospacedDigit()
                                Image(systemName: "checkmark")
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(.green)
                                    .accessibilityLabel("Ready")
                            } else {
                                Text("Finding…").font(.footnote.weight(.semibold)).foregroundStyle(.yellow)
                            }
                        }
                        .frame(minHeight: 24)
                        .accessibilityElement(children: .combine)
                    }
                }
                Button("Start Now", action: done)
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                Button("Cancel", role: .cancel) { run.discardJustStarted() }
                    .buttonStyle(.bordered)
            }
        }
        .onAppear { if allReady { done() } }
        .onChange(of: allReady) { _, ready in
            if ready { done() }
        }
        .task {
            do {
                try await Task.sleep(for: .seconds(60))
                done()
            } catch {
                return
            }
        }
    }
}
