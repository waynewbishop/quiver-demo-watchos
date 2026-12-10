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
                    HStack(alignment: .firstTextBaseline) {
                        Text(rehab.cap.map { "\(load) of \($0)" } ?? "Load \(load)")
                            .font(.headline)
                        Spacer(minLength: 4)
                        if let cadence = rehab.cadence {
                            Text("\(Int(cadence.rounded())) spm").font(.caption2)
                        }
                    }
                    if let cap = rehab.cap {
                        // The same Load bar as the Rehab page: quarters of the cap, red in the last one.
                        ZoneGauge(value: rehab.load, maximum: Double(cap))
                            .accessibilityLabel("Load against cap")
                            .accessibilityValue(rehab.inTarget.map {
                                $0.formatted(.percent.precision(.fractionLength(0))) + " of running in cadence target"
                            } ?? "")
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
}
