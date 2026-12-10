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

/// The plain rules behind the screens: score ranges, cadence zones, the walking gate, descent speed,
/// segment breaks and chart thinning.
@MainActor
final class DisplayRulesTests: XCTestCase {
    func testScoreRangeEdges() {
        XCTAssertEqual(ScoreRange(score: 0), .light)
        XCTAssertEqual(ScoreRange(score: 34.99), .light)
        XCTAssertEqual(ScoreRange(score: 35), .moderate)
        XCTAssertEqual(ScoreRange(score: 69.99), .moderate)
        XCTAssertEqual(ScoreRange(score: 70), .substantial)
        XCTAssertEqual(ScoreRange(score: 104.99), .substantial)
        XCTAssertEqual(ScoreRange(score: 105), .heavy)
        XCTAssertEqual(ScoreRange(score: 139.99), .heavy)
        XCTAssertEqual(ScoreRange(score: 140), .extreme)
    }

    func testCadenceZoneEdges() {
        let target = 158...166
        XCTAssertEqual(RehabSettings.zone(of: 158, target: target), .inTarget)
        XCTAssertEqual(RehabSettings.zone(of: 166, target: target), .inTarget)
        XCTAssertEqual(RehabSettings.zone(of: 157.9, target: target), .close)
        XCTAssertEqual(RehabSettings.zone(of: 155, target: target), .close)
        XCTAssertEqual(RehabSettings.zone(of: 154.9, target: target), .low)
        XCTAssertEqual(RehabSettings.zone(of: 169, target: target), .close)
        XCTAssertEqual(RehabSettings.zone(of: 169.1, target: target), .high)
    }

    func testWalkingGateNeedsBothLowCadenceAndSlowPace() {
        XCTAssertTrue(RehabMonitor.isWalking(cadence: 129.9, pace: 8.1))
        XCTAssertFalse(RehabMonitor.isWalking(cadence: 130, pace: 9))
        XCTAssertFalse(RehabMonitor.isWalking(cadence: 120, pace: 8))
        XCTAssertFalse(RehabMonitor.isWalking(cadence: 160, pace: 12))
    }

    func testDescentSpeedOnlyForDownhillWithAPace() {
        XCTAssertNil(RehabSummary.descentVerticalSpeed(grade: 0, pace: 6))
        XCTAssertNil(RehabSummary.descentVerticalSpeed(grade: 2, pace: 6))
        XCTAssertNil(RehabSummary.descentVerticalSpeed(grade: -5, pace: 0))
        XCTAssertEqual(RehabSummary.descentVerticalSpeed(grade: -5, pace: 6), 500)
    }

    func testSegmentsBreakOnGapsOverFiveSecondsAndAfterAPause() {
        var clock = EffortFrame.Clock()
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        XCTAssertTrue(clock.beginsSegment(at: start))
        XCTAssertFalse(clock.beginsSegment(at: start.addingTimeInterval(1)))
        XCTAssertFalse(clock.beginsSegment(at: start.addingTimeInterval(6)))
        XCTAssertTrue(clock.beginsSegment(at: start.addingTimeInterval(11.1)))
        XCTAssertTrue(clock.beginsSegment(at: start.addingTimeInterval(11.1)))
        clock.breakSegment()
        XCTAssertTrue(clock.beginsSegment(at: start.addingTimeInterval(12)))
    }

    func testThinningHalvesOnlyPastTheLimitAndKeepsTheStart() {
        let values = Array(0..<10)
        XCTAssertEqual(RunRecorder.thinned(values, limit: 10), values)
        XCTAssertEqual(RunRecorder.thinned(values, limit: 9), [0, 2, 4, 6, 8])
        XCTAssertEqual(RunRecorder.thinned([Int](), limit: 0), [])
    }

    func testThinningKeepsALongRunBounded() {
        var trace: [Int] = []
        for value in 0..<5_000 {
            trace.append(value)
            trace = RunRecorder.thinned(trace, limit: 240)
        }
        XCTAssertLessThanOrEqual(trace.count, 240)
        XCTAssertEqual(trace.first, 0)
    }
}
