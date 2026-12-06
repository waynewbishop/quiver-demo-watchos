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

final class RecoveryCompatibilityTests: XCTestCase {
    /// Loads the runner snapshot a 1.6.0 build wrote after four outdoor runs.
    private func legacySnapshotData() throws -> Data {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/runner-1.6.0.plist")
        return try Data(contentsOf: url)
    }

    @MainActor
    func testSnapshotFrom160RestoresBaselineAndSummary() throws {
        let saved = try PropertyListDecoder().decode(RunRecorder.Snapshot.self, from: legacySnapshotData())
        XCTAssertNotNil(saved.scorer.baseline)
        XCTAssertEqual(saved.scorer.sessionCount, 4)
        let result = try XCTUnwrap(saved.summary.result)
        XCTAssertEqual(saved.summary.scoredSeconds, 238)
        XCTAssertEqual(result.timerTime, 238)

        // The saved replay still reproduces the stored score, and keeps its original label.
        let replay = try XCTUnwrap(saved.replay)
        XCTAssertEqual(replay.version, "1.6.0")
        XCTAssertEqual(replay.result(), result)

        // The restored baseline keeps scoring the next run under the current release.
        var scorer = saved.scorer
        var next = RunReplay(version: TESScoring.version, startingModel: scorer, indoor: false)
        let start = Date(timeIntervalSince1970: 1_790_500_000)
        var samples: [RunEffortRecord.Sample] = []
        for index in 0..<40 {
            let frame = RunReplay.Frame(date: start.addingTimeInterval(Double(index * 2)), heartRate: 140,
                                        pace: 5.5, cadence: 160, grade: 1, verticalOscillation: 9,
                                        altitude: 100, heartRateTrust: 1, beginsSegment: index == 0)
            if let sample = next.append(frame, to: &scorer) { samples.append(sample) }
        }
        XCTAssertNotNil(scorer.currentResidual)
        XCTAssertEqual(samples.reduce(0) { $0 + $1.duration }, scorer.timerTime)
        XCTAssertNotNil(scorer.finalize())
        XCTAssertEqual(scorer.sessionCount, 5)
    }

    @MainActor
    func testCheckpointKeepsStartingModelAndVersion() throws {
        let saved = try PropertyListDecoder().decode(RunRecorder.Snapshot.self, from: legacySnapshotData())
        let checkpoint = RunRecorder.Checkpoint(
            start: .now, identifier: UUID(), intervals: nil, frames: [], efforts: [], timeline: [],
            routeArchive: nil, elevation: nil, lap: nil, startingModel: saved.scorer, version: "1.6.0"
        )
        let decoded = try PropertyListDecoder().decode(
            RunRecorder.Checkpoint.self, from: PropertyListEncoder().encode(checkpoint)
        )
        XCTAssertEqual(decoded.startingModel, saved.scorer)
        XCTAssertEqual(decoded.version, "1.6.0")
    }

    func testFrameDurationsMatchScoredTimeAcrossSegments() {
        var scorer = TrueEffortScore()
        var clock = EffortFrame.Clock()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var charted: TimeInterval = 0
        // Two segments separated by a 30-second gap the clock must not charge.
        for seconds in Array(stride(from: 0.0, through: 60, by: 2)) + Array(stride(from: 90.0, through: 150, by: 2)) {
            let date = start.addingTimeInterval(seconds)
            let frame = EffortFrame(date: date, heartRate: 135, pace: 5.4, cadence: 160, grade: 0,
                                    verticalOscillation: 9, altitude: 50, heartRateTrust: 1,
                                    beginsSegment: clock.beginsSegment(at: date))
            charted += frame.sample(in: &scorer)?.duration ?? 0
        }
        XCTAssertEqual(scorer.timerTime, 120)
        XCTAssertEqual(charted, scorer.timerTime)
    }
}
