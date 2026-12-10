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
import SwiftUI

/// Heart rate against expected across the run, as on the TES charts. The dashed line is what the workload
/// should produce. Above it, shading follows the app's colours: none within 5 bpm (the white line alone),
/// yellow from 5 to 10 bpm, red beyond 10. Below it, blue: a heart rate under expected is no warning.
struct ResidualChart: View {
    let points: [RunRecorder.ResidualPoint]

    /// Within this many bpm of expected gets no shading.
    static let onTarget = 5.0
    /// Beyond this many bpm the shading turns red; between the two it is yellow.
    static let wellOff = 10.0

    var body: some View {
        // Symmetric scale, at least ±15 bpm, so the zero line sits in the middle and red has room.
        let reach = max(15, points.map { abs($0.gap) }.max() ?? 0)
        Chart {
            RuleMark(y: .value("Expected", 0))
                .foregroundStyle(.white.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            ForEach(points) { point in
                // Each layer fills only the part of the area inside its range, so a gap of 12 shows yellow
                // from 5 to 10 and red from 10 to 12, and a gap under 5 shows nothing.
                shade(point, from: Self.onTarget, to: Self.wellOff, colour: .yellow, side: "yellow above")
                shade(point, from: Self.wellOff, to: .infinity, colour: .red, side: "red above")
                AreaMark(x: .value("Minutes", point.minutes),
                         yStart: .value("Expected", 0),
                         yEnd: .value("Below", min(point.gap, 0)),
                         series: .value("Side", "below"))
                    .foregroundStyle(Color.cyan.opacity(0.45))
                LineMark(x: .value("Minutes", point.minutes),
                         y: .value("Gap", point.gap),
                         series: .value("Side", "line"))
                    .foregroundStyle(.white)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
        }
        .chartYScale(domain: -reach...reach)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .overlay(alignment: .topLeading) {
            Text("+\(Int(reach.rounded()))").font(.system(size: 9)).foregroundStyle(.secondary)
        }
        .overlay(alignment: .bottomLeading) {
            Text("−\(Int(reach.rounded()))").font(.system(size: 9)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Heart rate against expected over the run")
        .accessibilityValue(summary)
    }

    /// Area from `inner` out towards `outer`, clipped to the point's gap: empty until the gap passes `inner`.
    private func shade(_ point: RunRecorder.ResidualPoint, from inner: Double, to outer: Double,
                       colour: Color, side: String) -> some ChartContent {
        let reached = inner > 0 ? min(max(point.gap, inner), outer) : max(min(point.gap, inner), outer)
        return AreaMark(x: .value("Minutes", point.minutes),
                        yStart: .value("Inner", inner),
                        yEnd: .value("Outer", reached),
                        series: .value("Side", side))
            .foregroundStyle(colour.opacity(0.55))
    }

    private var summary: String {
        guard let last = points.last else { return "No data yet" }
        let over = points.filter { $0.gap >= Self.onTarget }.count * 100 / max(points.count, 1)
        return "Now \(Int(last.gap.rounded())) bpm from expected. More than 5 bpm above for \(over) percent of the run."
    }
}
