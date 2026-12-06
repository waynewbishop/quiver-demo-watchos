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
import XCTest
@testable import TESDemoWatch

final class RunReplayTests: XCTestCase {
    @MainActor
    func testReplayPreservesResultAndExcludesGapFromActiveTime() throws {
        var live = TrueEffortScore()
        var replay = RunReplay(version: TESScoring.version, startingModel: live, indoor: false)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        for index in 0..<50 {
            let seconds = Double(index * 2 + (index >= 25 ? 120 : 0))
            let frame = RunReplay.Frame(
                date: start.addingTimeInterval(seconds), heartRate: 132, pace: 5.1, cadence: 158,
                grade: -6, verticalOscillation: 11, altitude: 100, heartRateTrust: 1,
                beginsSegment: index == 0 || index == 25
            )
            replay.append(frame, to: &live)
        }
        let finalized = live.finalize()
        let original = try XCTUnwrap(finalized)
        let encoded = try PropertyListEncoder().encode(replay)
        let decoded = try PropertyListDecoder().decode(RunReplay.self, from: encoded)
        XCTAssertEqual(original.timerTime, 96)
        XCTAssertEqual(original.elapsedTime, 218)
        XCTAssertEqual(decoded.result(), original)
    }

    func testEmptyReplayHasNoResult() {
        let replay = RunReplay(version: TESScoring.version, startingModel: TrueEffortScore(), indoor: false)
        XCTAssertNil(replay.result())
    }
}
