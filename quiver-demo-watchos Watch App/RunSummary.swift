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
import Quiver

/// The completed workout and the effort samples used in its summary.
struct RunSummary: Codable, Equatable, Sendable {
    struct EffortSample: Codable, Equatable, Sendable {
        let activeSeconds: TimeInterval
        let duration: TimeInterval
        let grade: Double
        let effort: EffortClass
        /// Whether the runner was walking, by Quiver's walking gate. nil in samples saved before Rehab Mode.
        var walking: Bool? = nil
    }

    let date: Date
    let seconds: TimeInterval
    let meters: Double
    let result: TESResult?
    let scoredSeconds: TimeInterval?
    let indoor: Bool?
    let timeline: [EffortSample]?
    let elevationMeters: Double?
    /// Load split, cadence and steep descent time. nil in summaries saved before Rehab Mode.
    var rehab: RehabSummary? = nil

    /// Time classified as Hard while the recorded grade was at or below −3%.
    var hardDownhillSeconds: TimeInterval {
        guard indoor == false, let timeline else { return 0 }
        return timeline.reduce(0) { total, sample in
            sample.effort == .hard && sample.grade <= -3 ? total + sample.duration : total
        }
    }
}
