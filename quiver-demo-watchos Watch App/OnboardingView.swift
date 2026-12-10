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

/// The first-launch screens: what TES is, what it reads, the runner's setup, and the baseline.
/// They show once; afterwards the app opens on the Start list.
struct OnboardingView: View {
    let run: RunRecorder
    let finish: () -> Void
    @AppStorage("distanceUnits") private var units = Locale.current.measurementSystem == .metric
    @AppStorage("intervalsEnabled") private var intervalsEnabled = false
    @AppStorage(RehabSettings.Key.enabled) private var rehabEnabled = false
    @State private var step = Step.welcome
    @State private var requesting = false

    private enum Step { case welcome, access, setup, baseline }

    var body: some View {
        ScrollView {
            Group {
                switch step {
                case .welcome: welcome
                case .access: access
                case .setup: setup
                case .baseline: baseline
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "gauge.with.dots.needle.67percent")
                .font(.title)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("True Effort").font(.title2.bold())
            Text("Scores how hard your legs worked on every run, from your watch alone.")
                .font(.footnote).foregroundStyle(.secondary)
            Button("Get Started") { step = .access }
                .buttonStyle(.borderedProminent)
        }
    }

    private var access: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What TES reads").font(.headline)
            reason("Heart rate", "Effort and your baseline")
            reason("Pace, cadence, VO", "How you’re moving")
            reason("Location", "Hills, from grade")
            reason("Health", "Saves each run")
            Button {
                requesting = true
                Task {
                    await run.requestAccess()
                    requesting = false
                    step = .setup
                }
            } label: {
                if requesting { ProgressView() } else { Text("Continue") }
            }
            .buttonStyle(.borderedProminent)
            .disabled(requesting)
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your runs").font(.headline)
            Toggle("Miles", isOn: Binding(get: { !units }, set: { units = !$0 }))
            Toggle("Run–Walk Intervals", isOn: $intervalsEnabled)
            Toggle("Rehab Mode", isOn: $rehabEnabled)
            Text("Rehab Mode shows cadence and a load cap while you run. Set run, walk and repeat times, and change any of these, in Run Settings.")
                .font(.footnote).foregroundStyle(.secondary)
            Button("Continue") { step = .baseline }
                .buttonStyle(.borderedProminent)
        }
    }

    private var baseline: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Learning you").font(.headline)
            Text(run.baselineRuns == 0
                 ? "Your first outdoor run starts your heart-rate baseline. It gets sharper with each run."
                 : run.baselineStatus)
                .font(.footnote).foregroundStyle(.secondary)
            HStack {
                Text("Runs so far").foregroundStyle(.secondary)
                Spacer()
                Text("\(run.baselineRuns)").fontWeight(.semibold)
            }
            .font(.footnote)
            ProgressView(value: Double(min(run.baselineRuns, 8)), total: 8)
            Text("Until then, effort comes from how you move.")
                .font(.footnote).foregroundStyle(.secondary)
            Button("Start Running", action: finish)
                .buttonStyle(.borderedProminent)
        }
    }

    private func reason(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.footnote.weight(.semibold))
            Text(detail).font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
