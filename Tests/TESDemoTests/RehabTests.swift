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
import XCTest
@testable import TESDemoWatch

final class RehabTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private let settings = RehabSettings(enabled: true, cadenceTarget: 158...166, loadCap: 25,
                                         cadenceTaps: true, driftAlert: true)

    func testCadenceTapsOnceAfterTenSecondsOutsideTarget() {
        var monitor = RehabMonitor(settings: settings)
        var taps = 0
        for second in stride(from: 0, through: 30, by: 2) {
            let events = monitor.update(at: start.addingTimeInterval(Double(second)), cadence: 150, pace: 6.5, score: nil)
            taps += events.filter { $0 == .cadenceOutsideTarget }.count
        }
        XCTAssertEqual(taps, 1)
        XCTAssertEqual(monitor.status.cadenceState, .low)
    }

    func testCadenceExcursionRestartsAfterASamplingGapOrPause() {
        var monitor = RehabMonitor(settings: settings)
        XCTAssertTrue(monitor.update(at: start, cadence: 150, pace: 6.5, score: nil).isEmpty)
        // A minute without readings: the second out-of-range reading starts a new excursion.
        XCTAssertTrue(monitor.update(at: start.addingTimeInterval(60), cadence: 150, pace: 6.5, score: nil).isEmpty)
        monitor.breakContinuity()
        XCTAssertTrue(monitor.update(at: start.addingTimeInterval(62), cadence: 150, pace: 6.5, score: nil).isEmpty)
        XCTAssertTrue(monitor.update(at: start.addingTimeInterval(70), cadence: 150, pace: 6.5, score: nil).isEmpty)
    }

    func testWalkingNeverTapsAndReadsAsWalking() {
        var monitor = RehabMonitor(settings: settings)
        var events: [RehabMonitor.Event] = []
        for second in stride(from: 0, through: 30, by: 2) {
            events += monitor.update(at: start.addingTimeInterval(Double(second)), cadence: 118, pace: 11.8, score: nil)
        }
        XCTAssertTrue(events.isEmpty)
        XCTAssertEqual(monitor.status.cadenceState, .walking)
    }

    func testCapAlertsFireOnceAtNinetyPercentAndOnceAtTheCap() {
        var monitor = RehabMonitor(settings: settings)
        var levels: [RehabMonitor.CapLevel] = []
        for (index, score) in [10.0, 20, 22.5, 23, 24, 25, 26].enumerated() {
            for event in monitor.update(at: start.addingTimeInterval(Double(index * 10)), cadence: 162, pace: 6.5, score: score) {
                if case .cap(let level) = event { levels.append(level) }
            }
        }
        XCTAssertEqual(levels, [.nearly, .reached])
    }

    func testPaceCreepIsReportedOnceAgainstTheSessionsTypicalPace() {
        var monitor = RehabMonitor(settings: settings)
        var creeps = 0
        for second in stride(from: 0, through: 240, by: 2) {
            let pace = second < 200 ? 7.0 : 6.5
            let events = monitor.update(at: start.addingTimeInterval(Double(second)), cadence: 162, pace: pace, score: nil)
            creeps += events.filter { $0 == .paceCreeping }.count
        }
        XCTAssertEqual(creeps, 1)
        XCTAssertEqual(monitor.status.paceGain ?? 0, 0.5, accuracy: 0.01)
    }

    func testRehabModeOffReportsNothing() {
        var monitor = RehabMonitor(settings: .off)
        XCTAssertTrue(monitor.update(at: start, cadence: 150, pace: 6, score: 30).isEmpty)
    }

    func testAutomaticTargetStartsFromTheFirstRunAndThenMovesHalfway() {
        let first = RehabSettings.nextCadenceTarget(current: nil, runningCadence: 161.6)
        XCTAssertEqual(first, 158...166)
        XCTAssertEqual(RehabSettings.nextCadenceTarget(current: first, runningCadence: 166), 160...168)
    }

    func testFrameStatsCountRunningTimeOnlyAndSkipSegmentGaps() {
        func frame(_ second: Double, cadence: Double, pace: Double, grade: Double = 0, begins: Bool = false) -> EffortFrame {
            EffortFrame(date: start.addingTimeInterval(second), heartRate: 130, pace: pace, cadence: cadence, grade: grade,
                        verticalOscillation: 8, altitude: 100, heartRateTrust: 1, beginsSegment: begins)
        }
        let frames = [
            frame(0, cadence: 162, pace: 7, begins: true), frame(2, cadence: 170, pace: 7),
            frame(4, cadence: 118, pace: 12), frame(6, cadence: 160, pace: 7.5, grade: -10),
            frame(8, cadence: 160, pace: 7.5, grade: -10), frame(100, cadence: 160, pace: 7, begins: true)
        ]
        let stats = RehabSummary.frameStats(frames, target: 158...166, indoor: false)
        XCTAssertEqual(stats.runningSeconds, 6)
        XCTAssertEqual(stats.inTargetSeconds, 4)
        XCTAssertEqual(stats.steepDescentSeconds, 2)
        XCTAssertEqual(stats.runningCadence ?? 0, (162 * 2 + 170 * 2 + 160 * 2) / 6, accuracy: 0.001)
    }

    func testCloseToTheTargetReadsAsCloseAndNeverTaps() {
        var monitor = RehabMonitor(settings: settings)
        var events: [RehabMonitor.Event] = []
        for second in stride(from: 0, through: 30, by: 2) {
            events += monitor.update(at: start.addingTimeInterval(Double(second)), cadence: 156, pace: 6.5, score: nil)
        }
        XCTAssertTrue(events.isEmpty)
        XCTAssertEqual(monitor.status.cadenceState, .close)
        XCTAssertEqual(RehabSettings.zone(of: 169, target: 158...166), .close)
        XCTAssertEqual(RehabSettings.zone(of: 170, target: 158...166), .high)
    }
}
