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

import Foundation

/// The completed-run information shared with WidgetKit.
struct RunGlance: Codable, Equatable, Sendable {
    static let suite = "group.com.arbutusinc.tes-demo"
    static let storageKey = "lastRunGlance"
    static let unitsKey = "distanceUnits"

    let date: Date
    let meters: Double
    let score: Double?
}

/// The last Rehab run's figures the Rehab Load complication shows. Saved under its own key, so a
/// regular run doesn't replace them.
struct RehabGlance: Codable, Equatable, Sendable {
    static let storageKey = "lastRehabGlance"

    let date: Date
    /// Raw TES load, the same measure the live cap alert uses.
    let load: Double
    let cap: Int?
    let cadence: Double?
    let inTarget: Double?
}
