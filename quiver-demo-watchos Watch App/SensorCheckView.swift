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

/// Shown as a run begins: which of the sensors TES needs are live. It closes itself once they all are,
/// after a minute, or when the runner taps Start Now. The workout is already recording underneath.
struct SensorCheckView: View {
    let run: RunRecorder
    let done: () -> Void

    private struct Check: Identifiable {
        let name: String
        let ready: Bool
        var id: String { name }
    }

    private var checks: [Check] {
        var list = [Check(name: "Heart rate", ready: run.heartRate != nil),
                    Check(name: "Cadence", ready: run.cadence != nil),
                    Check(name: "Bounce", ready: run.verticalOscillation != nil)]
        if !run.isIndoor { list.append(Check(name: "GPS grade", ready: run.grade != nil)) }
        return list
    }

    private var allReady: Bool { checks.allSatisfy(\.ready) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Starting run").font(.headline)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(checks) { check in
                        HStack {
                            Text(check.name)
                            Spacer()
                            Text(check.ready ? "Ready" : "Finding…")
                                .fontWeight(.semibold)
                                .foregroundStyle(check.ready ? Color.cyan : Color.orange)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .font(.footnote)
                Text("Effort starts scoring once all are live.")
                    .font(.caption2).foregroundStyle(.secondary)
                Button("Start Now", action: done)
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
