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

/// Live TES on the Pace page: the score and its range name above a segmented bar, one segment per range
/// (Light, Moderate, Substantial, Heavy), like Garmin's colour-zoned gauges. Built on SwiftUI's Gauge with
/// the accessoryLinear style, so it reads as a standard watchOS gauge and VoiceOver gets the value.
struct TESGauge: View {
    let score: Double?

    /// The scale ends at 140, the top of Heavy; anything above pins the marker at the end.
    static let maximum = 140.0

    /// Hard colour stops at 35, 70 and 105, so each range is a solid segment.
    static let zones = Gradient(stops: [
        .init(color: .green, location: 0), .init(color: .green, location: 0.25),
        .init(color: .yellow, location: 0.25), .init(color: .yellow, location: 0.5),
        .init(color: .orange, location: 0.5), .init(color: .orange, location: 0.75),
        .init(color: .red, location: 0.75), .init(color: .red, location: 1)
    ])

    var body: some View {
        let range = score.map { ScoreRange(score: $0) }
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("TES").font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Text(score.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—")
                    .font(.headline)
                if let range {
                    Text(range.rawValue).font(.caption).foregroundStyle(Self.color(for: range))
                }
            }
            Gauge(value: min(max(score ?? 0, 0), Self.maximum), in: 0...Self.maximum) {
                EmptyView()
            }
            .gaugeStyle(.accessoryLinear)
            .tint(Self.zones)
            .opacity(score == nil ? 0.4 : 1)
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("True Effort Score")
        .accessibilityValue(score.map { "\(Int($0.rounded())), \(range?.rawValue ?? "")" } ?? "Not scored yet")
    }

    static func color(for range: ScoreRange) -> Color {
        switch range {
        case .light: .green
        case .moderate: .yellow
        case .substantial: .orange
        case .heavy, .extreme: .red
        }
    }
}

/// The TES inputs the Pace page doesn't already show, in one small row under the gauge:
/// cadence, grade and vertical oscillation. Heart rate and pace are already on the page above.
struct TESInputsRow: View {
    let cadence: Double?
    let grade: Double?
    let verticalOscillation: Double?

    var body: some View {
        HStack(spacing: 0) {
            item(cadence.map { "\(Int($0.rounded()))" }, unit: "spm", label: "Cadence")
            Spacer(minLength: 4)
            item(grade.map { $0.formatted(.number.precision(.fractionLength(1))) }, unit: "%", label: "Grade")
            Spacer(minLength: 4)
            item(verticalOscillation.map { $0.formatted(.number.precision(.fractionLength(1))) }, unit: "cm",
                 label: "Vertical oscillation")
        }
        .font(.caption2)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private func item(_ value: String?, unit: String, label: String) -> some View {
        Text("\(Text(value ?? "—").foregroundStyle(.primary)) \(Text(unit).foregroundStyle(.secondary))")
            .accessibilityLabel("\(label) \(value ?? "unavailable") \(value == nil ? "" : unit)")
    }
}
