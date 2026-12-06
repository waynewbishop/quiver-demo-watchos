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

/// Captures the exact inputs to a scored workout and the model that began it.
struct RunReplay: Codable, Equatable, Sendable {
    /// Frames keep their original encoding, so older snapshots and checkpoints still decode.
    typealias Frame = EffortFrame

    let version: String
    let startingModel: TrueEffortScore
    let indoor: Bool
    private(set) var frames: [Frame] = []

    /// Records a frame through the shared scoring path and returns its chart sample, if TES scored it.
    @discardableResult
    mutating func append(_ frame: Frame, to scorer: inout TrueEffortScore) -> RunEffortRecord.Sample? {
        frames.append(frame)
        return frame.sample(in: &scorer)
    }

    /// Recreates the result with the original model and the original sample times.
    func result() -> TESResult? {
        var scorer = startingModel
        scorer.location = indoor ? .indoor : .outdoor
        for frame in frames {
            frame.record(in: &scorer)
        }
        return scorer.finalize()
    }
}
