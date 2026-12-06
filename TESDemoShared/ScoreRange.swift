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

/// The named ranges on the adjusted score, from Table 1 of the TES white paper.
nonisolated enum ScoreRange: String, CaseIterable, Sendable {
    case light = "Light"
    case moderate = "Moderate"
    case substantial = "Substantial"
    case heavy = "Heavy"
    case extreme = "Extreme"

    /// Places an adjusted score in its named range; each boundary is about one hour at the next category.
    init(score: Double) {
        switch score {
        case ..<35: self = .light
        case ..<70: self = .moderate
        case ..<105: self = .substantial
        case ..<140: self = .heavy
        default: self = .extreme
        }
    }

    /// The score span and the continuous effort it represents.
    var meaning: String {
        switch self {
        case .light: "Under 35 · up to an hour at Easy"
        case .moderate: "35–70 · up to an hour at Tempo"
        case .substantial: "70–105 · up to an hour at Threshold"
        case .heavy: "105–140 · up to an hour at Hard"
        case .extreme: "140 and above · more than an hour at Hard"
        }
    }
}
