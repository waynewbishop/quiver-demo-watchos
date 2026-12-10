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

/// The run summary: older saved runs still open, the TES inputs average the way TES saw them, and the
/// load and downhill figures add up.
@MainActor
final class RunSummaryTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func frame(at seconds: TimeInterval, heartRate: Double, cadence: Double = 160,
                       begins: Bool = false) -> EffortFrame {
        EffortFrame(date: start.addingTimeInterval(seconds), heartRate: heartRate, pace: 6, cadence: cadence,
                    grade: 1, verticalOscillation: 8, altitude: 100, heartRateTrust: 1, beginsSegment: begins)
    }

    private func legacySnapshot() throws -> RunRecorder.Snapshot {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/runner-1.6.0.plist")
        return try PropertyListDecoder().decode(RunRecorder.Snapshot.self, from: Data(contentsOf: url))
    }

    // MARK: Saved runs

    @MainActor
    func testSummariesSavedBeforeTheChartAndAveragesStillOpen() throws {
        let summary = try legacySnapshot().summary
        XCTAssertNotNil(summary.result)
        XCTAssertNil(summary.inputs)
        XCTAssertNil(summary.residualTrace)
    }

    @MainActor
    func testNewSummariesKeepTheChartAndAveragesWhenSaved() throws {
        var summary = try legacySnapshot().summary
        summary.inputs = RunSummary.InputAverages(heartRate: 131, pace: 7.2, cadence: 158, grade: 0.4,
                                                  verticalOscillation: 8.6)
        summary.residualTrace = [RunRecorder.ResidualPoint(id: 1, minutes: 0.2, gap: -3),
                                 RunRecorder.ResidualPoint(id: 2, minutes: 0.4, gap: 6)]
        let data = try PropertyListEncoder().encode(summary)
        XCTAssertEqual(try PropertyListDecoder().decode(RunSummary.self, from: data), summary)
    }

    // MARK: Input averages

    func testAveragesWeightEachFrameByTheTimeUntilTheNext() throws {
        // 100 bpm held for 1 s, then 200 bpm for 3 s; the last frame carries no time.
        let averages = try XCTUnwrap(RunSummary.InputAverages.from([
            frame(at: 0, heartRate: 100, begins: true), frame(at: 1, heartRate: 200), frame(at: 4, heartRate: 100)
        ]))
        XCTAssertEqual(averages.heartRate, 175, accuracy: 1e-9)
        XCTAssertEqual(averages.pace, 6, accuracy: 1e-9)
        XCTAssertEqual(averages.verticalOscillation, 8, accuracy: 1e-9)
    }

    func testAveragesSkipGapsAndNewSegments() throws {
        let averages = try XCTUnwrap(RunSummary.InputAverages.from([
            frame(at: 0, heartRate: 120, begins: true), frame(at: 2, heartRate: 999),
            // A 10 s gap: the 999 frame carries no time.
            frame(at: 12, heartRate: 999, begins: true),
            // A new segment after a pause: the frame before it carries no time either.
            frame(at: 14, heartRate: 120, begins: true), frame(at: 16, heartRate: 120)
        ]))
        XCTAssertEqual(averages.heartRate, 120, accuracy: 1e-9)
    }

    func testNoAveragesWithoutTwoUsableFrames() {
        XCTAssertNil(RunSummary.InputAverages.from([]))
        XCTAssertNil(RunSummary.InputAverages.from([frame(at: 0, heartRate: 120, begins: true)]))
    }

    // MARK: Downhill and load

    private func summary(indoor: Bool, timeline: [RunSummary.EffortSample]) -> RunSummary {
        RunSummary(date: start, seconds: 600, meters: 1500, result: nil, scoredSeconds: 600, indoor: indoor,
                   timeline: timeline, elevationMeters: nil)
    }

    func testHardDownhillCountsOnlyHardTimeAtMinusThreePercentOrSteeper() {
        let timeline = [
            RunSummary.EffortSample(activeSeconds: 0, duration: 60, grade: -5, effort: .hard),
            RunSummary.EffortSample(activeSeconds: 60, duration: 30, grade: -3, effort: .hard),
            RunSummary.EffortSample(activeSeconds: 90, duration: 40, grade: -2.9, effort: .hard),
            RunSummary.EffortSample(activeSeconds: 130, duration: 20, grade: -6, effort: .easy)
        ]
        XCTAssertEqual(summary(indoor: false, timeline: timeline).hardDownhillSeconds, 90)
        XCTAssertEqual(summary(indoor: true, timeline: timeline).hardDownhillSeconds, 0)
    }

    @MainActor
    func testLoadSplitAlwaysAddsUpToTheScore() throws {
        let result = try XCTUnwrap(legacySnapshot().summary.result)

        let none = RehabSummary.loadSplit(result, timeline: [])
        XCTAssertEqual(none.walking, 0)
        XCTAssertEqual(none.running, result.adjusted, accuracy: 1e-9)

        let some = RehabSummary.loadSplit(result, timeline: [
            RunSummary.EffortSample(activeSeconds: 0, duration: 30, grade: 0, effort: .easy, walking: true),
            RunSummary.EffortSample(activeSeconds: 30, duration: 60, grade: 0, effort: .easy, walking: false)
        ])
        XCTAssertGreaterThan(some.walking, 0)
        XCTAssertEqual(some.running + some.walking, result.adjusted, accuracy: 1e-9)

        // Walking can never claim more than the whole score.
        let all = RehabSummary.loadSplit(result, timeline: [
            RunSummary.EffortSample(activeSeconds: 0, duration: 100_000, grade: 0, effort: .hard, walking: true)
        ])
        XCTAssertEqual(all.walking, result.adjusted, accuracy: 1e-9)
        XCTAssertEqual(all.running, 0, accuracy: 1e-9)
    }

    @MainActor
    func testOlderSamplesWithoutTheWalkingFlagTreatRecoveryAsWalking() throws {
        let result = try XCTUnwrap(legacySnapshot().summary.result)
        let split = RehabSummary.loadSplit(result, timeline: [
            RunSummary.EffortSample(activeSeconds: 0, duration: 60, grade: 0, effort: .recovery),
            RunSummary.EffortSample(activeSeconds: 60, duration: 60, grade: 0, effort: .easy)
        ])
        let recoveryOnly = RehabSummary.loadSplit(result, timeline: [
            RunSummary.EffortSample(activeSeconds: 0, duration: 60, grade: 0, effort: .recovery)
        ])
        XCTAssertEqual(split.walking, recoveryOnly.walking, accuracy: 1e-9)
        XCTAssertGreaterThan(split.walking, 0)
    }
}
