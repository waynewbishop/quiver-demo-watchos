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

/// The Rehab page: cadence against its target, live load against the cap, and whether pace is creeping.
struct RehabPageView: View {
    let run: RunRecorder
    let pace: (Double?) -> String
    let clock: (TimeInterval) -> String
    /// Seconds a gain of 1 min/km is worth in the runner's units: 60 for kilometres, about 96.6 for miles.
    let secondsPerPaceUnit: Double

    var body: some View {
        let status = run.rehabStatus
        let settings = run.rehabSettings
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Cadence").foregroundStyle(.secondary)
                Spacer()
                if let segment {
                    Text(segment).foregroundStyle(status.walking ? Color.cyan : Color.secondary)
                }
            }
            .font(.caption)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(run.cadence.map { String(Int($0.rounded())) } ?? "—")
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .foregroundStyle(cadenceColor(status))
                Text("spm").font(.caption).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            if let target = settings.cadenceTarget {
                CadenceTargetBar(cadence: status.walking ? nil : run.cadence, target: target,
                                 color: cadenceColor(status))
            } else {
                Text("Your cadence target appears after your first run.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let cap = settings.loadCap {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("Load").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(run.liveScore.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—")
                            .font(.title3.weight(.semibold))
                        Text("/ \(cap)").font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    // Same look as the TES gauge on the Pace page: solid green, yellow, orange and red
                    // quarters, here of your load cap, with the standard marker at the current load.
                    Gauge(value: min(max(run.liveScore ?? 0, 0), Double(cap)), in: 0...Double(cap)) {
                        EmptyView()
                    }
                    .gaugeStyle(.accessoryLinear)
                    .tint(TESGauge.zones)
                    .opacity(run.liveScore == nil ? 0.4 : 1)
                    .accessibilityHidden(true)
                }
            }
            HStack {
                Text("Pace").foregroundStyle(.secondary)
                Spacer()
                Text(paceText(status))
                    .fontWeight(.semibold)
                    .foregroundStyle(status.paceGain == nil ? Color.primary : Color.orange)
                    .minimumScaleFactor(0.7)
            }
            .font(.caption)
            .accessibilityElement(children: .combine)
        }
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, 8)
    }

    /// The walk–run interval position, worded as running and walking.
    private var segment: String? {
        guard let plan = run.intervalPlan, let position = run.interval else { return nil }
        switch position.phase {
        case .warmup:
            return "Warm-up \(clock(plan.warmupSeconds - position.remaining)) of \(clock(plan.warmupSeconds))"
        case .cooldown:
            return "Cool-down \(clock(plan.cooldownSeconds - position.remaining)) of \(clock(plan.cooldownSeconds))"
        case .work:
            return "Run \(clock(plan.workSeconds - position.remaining)) of \(clock(plan.workSeconds))"
        case .recovery:
            return "Walk \(clock(plan.recoverySeconds - position.remaining)) of \(clock(plan.recoverySeconds))"
        case .complete:
            return nil
        }
    }

    private func cadenceColor(_ status: RehabMonitor.Status) -> Color {
        switch status.cadenceState {
        case .inTarget: .white
        case .close: .yellow
        case .low, .high: .red
        case .walking: .secondary
        case .noTarget: .primary
        }
    }

    private func paceText(_ status: RehabMonitor.Status) -> String {
        if status.walking { return "Walking " + pace(run.pace) }
        if let gain = status.paceGain { return "↑ " + clock((gain * secondsPerPaceUnit).rounded()) + " faster" }
        return "Steady " + pace(status.runningPace ?? run.pace)
    }
}

/// A track from eight steps below the target to nine above. The target is shaded white with the close zone
/// either side of it in yellow, and a marker sits at the cadence.
struct CadenceTargetBar: View {
    let cadence: Double?
    let target: ClosedRange<Int>
    let color: Color

    /// Where the cadence sits, in words, so the bar doesn't rely on colour or marker position alone.
    private var cue: String? {
        guard let cadence else { return nil }
        switch RehabSettings.zone(of: cadence, target: target) {
        case .inTarget: return "On target"
        case .close: return cadence < Double(target.lowerBound) ? "Just below" : "Just above"
        case .low: return "Below target"
        case .high: return "Above target"
        }
    }

    var body: some View {
        let low = Double(target.lowerBound - 8)
        let high = Double(target.upperBound + 9)
        VStack(spacing: 2) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let x = { (value: Double) in width * min(1, max(0, (value - low) / (high - low))) }
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.gray.opacity(0.35)).frame(height: 8)
                    let closeLow = Double(target.lowerBound - RehabSettings.closeMargin)
                    let closeHigh = Double(target.upperBound + RehabSettings.closeMargin)
                    Capsule().fill(Color.yellow.opacity(0.35))
                        .frame(width: x(closeHigh) - x(closeLow), height: 8)
                        .offset(x: x(closeLow))
                    Capsule().fill(Color.white.opacity(0.35))
                        .frame(width: x(Double(target.upperBound)) - x(Double(target.lowerBound)), height: 8)
                        .offset(x: x(Double(target.lowerBound)))
                    if let cadence {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(color)
                            .frame(width: 3, height: 14)
                            .offset(x: x(cadence) - 1.5)
                    }
                }
                .frame(height: 14)
            }
            .frame(height: 14)
            HStack {
                Text("\(Int(low))")
                Spacer()
                Text(cue.map { "\($0) · \(target.lowerBound)–\(target.upperBound)" }
                     ?? "target \(target.lowerBound)–\(target.upperBound)")
                Spacer()
                Text("\(Int(high))")
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cadence target \(target.lowerBound) to \(target.upperBound) steps a minute")
        .accessibilityValue(cue ?? "No running cadence")
    }
}
