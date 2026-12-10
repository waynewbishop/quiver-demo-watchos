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

struct LastRunWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LastRun", provider: RunGlanceProvider()) { entry in
            VStack(alignment: .leading) {
                Label("Last Run", systemImage: "figure.run")
                    .font(.caption)
                    .widgetAccentable()
                if let run = entry.run {
                    let distance = run.meters / (entry.metric ? 1000 : 1609.344)
                    HStack(alignment: .firstTextBaseline) {
                        Text(distance.formatted(.number.precision(.fractionLength(1))) + (entry.metric ? " km" : " mi"))
                            .font(.headline)
                        Spacer(minLength: 4)
                        if let score = run.score {
                            Text("TES " + score.formatted(.number.precision(.fractionLength(0))))
                                .font(.headline)
                        }
                    }
                    if let score = run.score {
                        // The same gauge as the Pace page; VoiceOver reads the range name.
                        ZoneGauge(value: score, maximum: WidgetGauges.tesMaximum)
                            .accessibilityLabel("True Effort Score")
                            .accessibilityValue("\(Int(score.rounded())), \(ScoreRange(score: score).rawValue)")
                    }
                } else {
                    Text("Start a run").font(.headline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(URL(string: entry.run == nil ? "tes-demo-run://start" : "tes-demo-run://last"))
            .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Last Run")
        .description("See distance and True Effort Score from your latest run.")
        .supportedFamilies([.accessoryRectangular])
    }
}
