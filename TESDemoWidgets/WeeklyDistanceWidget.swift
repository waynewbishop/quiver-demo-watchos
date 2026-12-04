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

struct WeeklyDistanceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WeeklyDistance", provider: WeeklyDistanceProvider()) { entry in
            let distance = entry.meters / (entry.metric ? 1000 : 1609.344)
            Image(systemName: "figure.run")
                .widgetLabel {
                    Text(distance.formatted(.number.precision(.fractionLength(1))) + (entry.metric ? " km" : " mi"))
                }
                .accessibilityLabel("Distance this week")
                .accessibilityValue(distance.formatted(.number.precision(.fractionLength(1))) + (entry.metric ? " kilometers" : " miles"))
                .widgetURL(URL(string: "tes-demo-run://start"))
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("This Week")
        .description("See your running distance for the current week.")
        .supportedFamilies([.accessoryCorner])
    }
}
