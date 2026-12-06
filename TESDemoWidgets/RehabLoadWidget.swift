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
import WidgetKit

/// The last Rehab run's load against its cap, with its running cadence. Opens the summary.
struct RehabLoadWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RehabLoad", provider: RunGlanceProvider()) { entry in
            VStack(alignment: .leading) {
                Label("Rehab Load", systemImage: "gauge.with.dots.needle.67percent")
                    .font(.caption)
                    .widgetAccentable()
                if let rehab = entry.rehab {
                    let load = rehab.load.formatted(.number.precision(.fractionLength(0)))
                    Text(rehab.cap.map { "\(load) of \($0)" } ?? "Load \(load)")
                        .font(.headline)
                    if let detail = detail(for: rehab) {
                        Text(detail).font(.caption2)
                    }
                } else {
                    Text("No Rehab run yet").font(.headline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(URL(string: entry.rehab == nil ? "tes-demo-run://start" : "tes-demo-run://last"))
            .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Rehab Load")
        .description("See your last Rehab run's load against its cap, and your running cadence.")
        .supportedFamilies([.accessoryRectangular])
    }

    private func detail(for rehab: RehabGlance) -> String? {
        let cadence = rehab.cadence.map { "\(Int($0.rounded())) spm" }
        let target = rehab.inTarget.map { $0.formatted(.percent.precision(.fractionLength(0))) + " in target" }
        let parts = [cadence, target].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
