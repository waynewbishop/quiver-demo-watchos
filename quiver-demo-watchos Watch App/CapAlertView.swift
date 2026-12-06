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

/// Shown over any run page at 90% of the load cap and again at the cap. It never ends the run.
struct CapAlertView: View {
    let level: RehabMonitor.CapLevel
    let score: Double
    let cap: Int
    let minutesToCap: Double?
    let dismiss: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Image(systemName: "gauge.with.dots.needle.100percent")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text(level == .reached ? "Load cap reached" : "Nearly there").font(.headline)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(score.formatted(.number.precision(.fractionLength(0))))
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                    Text("/ \(cap)").foregroundStyle(.secondary)
                }
                .monospacedDigit()
                .accessibilityElement(children: .combine)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button(level == .reached ? "Walk It In" : "OK", action: dismiss)
                    .buttonStyle(.borderedProminent)
                if level == .reached {
                    Button("Keep Running", action: dismiss)
                }
            }
        }
    }

    private var detail: String {
        if level == .reached { return "Today’s limit" }
        guard let minutes = minutesToCap else { return "Close to today’s limit" }
        return minutes < 1 ? "Under a minute of running left" : "About \(Int(minutes.rounded())) min of running left"
    }
}
