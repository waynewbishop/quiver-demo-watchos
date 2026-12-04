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

struct StartRunWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StartRun", provider: RunGlanceProvider()) { _ in
            Label("Start Run", systemImage: "figure.run")
                .labelStyle(.iconOnly)
                .font(.title3)
                .widgetURL(URL(string: "tes-demo-run://start"))
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Start Run")
        .description("Open the TES demo to start a run.")
        .supportedFamilies([.accessoryCircular])
    }
}
