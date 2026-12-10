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

/// The same solid colour quarters as the TES gauge in the app: green, yellow, orange, red.
enum WidgetGauges {
    static let zones = Gradient(stops: [
        .init(color: .green, location: 0), .init(color: .green, location: 0.25),
        .init(color: .yellow, location: 0.25), .init(color: .yellow, location: 0.5),
        .init(color: .orange, location: 0.5), .init(color: .orange, location: 0.75),
        .init(color: .red, location: 0.75), .init(color: .red, location: 1)
    ])

    /// The TES scale ends at 140, the top of Heavy.
    static let tesMaximum = 140.0
}

/// A thin linear gauge in the app's colours. On a tinted watch face the system draws it in the face's tint.
struct ZoneGauge: View {
    let value: Double
    let maximum: Double

    var body: some View {
        Gauge(value: min(max(value, 0), maximum), in: 0...maximum) { EmptyView() }
            .gaugeStyle(.accessoryLinear)
            .tint(WidgetGauges.zones)
            .widgetAccentable()
    }
}
