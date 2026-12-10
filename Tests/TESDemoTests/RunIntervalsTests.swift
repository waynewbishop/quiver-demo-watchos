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

final class RunIntervalsTests: XCTestCase {
    private func plan(warmup: TimeInterval = 300, cooldown: TimeInterval = 300) -> RunIntervals {
        RunIntervals(repetitions: 2, workSeconds: 525, recoverySeconds: 120,
                     warmupSeconds: warmup, cooldownSeconds: cooldown)!
    }

    func testTotalLeavesNoWalkAfterTheLastRun() {
        // 5:00 warm-up + 8:45 run + 2:00 walk + 8:45 run + 5:00 cool-down.
        XCTAssertEqual(plan().totalSeconds, 300 + 525 + 120 + 525 + 300)
        XCTAssertEqual(plan().runningSeconds, 1050)
    }

    func testPhasesRunInOrder() {
        let p = plan()
        XCTAssertEqual(p.position(at: 0).phase, .warmup)
        XCTAssertEqual(p.position(at: 299).remaining, 1)
        XCTAssertEqual(p.position(at: 300).phase, .work(1))
        XCTAssertEqual(p.position(at: 825).phase, .recovery(1))
        XCTAssertEqual(p.position(at: 945).phase, .work(2))
        XCTAssertEqual(p.position(at: 1470).phase, .cooldown)
        XCTAssertEqual(p.position(at: 1769).remaining, 1)
        XCTAssertEqual(p.position(at: 1770).phase, .complete)
    }

    func testNoWarmupOrCooldownBehavesAsBefore() {
        let p = plan(warmup: 0, cooldown: 0)
        XCTAssertEqual(p.position(at: 0).phase, .work(1))
        XCTAssertEqual(p.position(at: 1170).phase, .complete)
    }

    func testOldCheckpointsWithoutWarmupStillDecode() throws {
        let json = #"{"repetitions":6,"workSeconds":120,"recoverySeconds":60}"#
        let decoded = try JSONDecoder().decode(RunIntervals.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.warmupSeconds, 0)
        XCTAssertEqual(decoded.cooldownSeconds, 0)
        XCTAssertEqual(decoded.position(at: 0).phase, .work(1))
    }

    func testRoundTripKeepsWarmupAndCooldown() throws {
        let data = try JSONEncoder().encode(plan())
        XCTAssertEqual(try JSONDecoder().decode(RunIntervals.self, from: data), plan())
    }

    func testInvalidSettingsMakeNoPlan() {
        XCTAssertNil(RunIntervals(repetitions: 0, workSeconds: 60, recoverySeconds: 60))
        XCTAssertNil(RunIntervals(repetitions: 21, workSeconds: 60, recoverySeconds: 60))
        XCTAssertNil(RunIntervals(repetitions: 2, workSeconds: 0, recoverySeconds: 60))
        XCTAssertNil(RunIntervals(repetitions: 2, workSeconds: 60, recoverySeconds: 0))
        XCTAssertNil(RunIntervals(repetitions: 2, workSeconds: 60, recoverySeconds: 60, warmupSeconds: -1))
        XCTAssertNil(RunIntervals(repetitions: 2, workSeconds: 60, recoverySeconds: 60, cooldownSeconds: -1))
        XCTAssertNil(RunIntervals(repetitions: 2, workSeconds: .infinity, recoverySeconds: 60))
        XCTAssertNotNil(RunIntervals(repetitions: 20, workSeconds: 1800, recoverySeconds: 900))
    }

    func testASingleRunGoesStraightToTheCooldown() throws {
        let plan = try XCTUnwrap(RunIntervals(repetitions: 1, workSeconds: 60, recoverySeconds: 30, cooldownSeconds: 60))
        XCTAssertEqual(plan.totalSeconds, 120)
        XCTAssertEqual(plan.position(at: 59).phase, .work(1))
        XCTAssertEqual(plan.position(at: 60).phase, .cooldown)
        XCTAssertEqual(plan.position(at: 120).phase, .complete)
    }

    func testEachBlockChangesOnTheExactSecond() throws {
        let plan = try XCTUnwrap(RunIntervals(repetitions: 3, workSeconds: 90, recoverySeconds: 30))
        XCTAssertEqual(plan.position(at: 89.999).phase, .work(1))
        XCTAssertEqual(plan.position(at: 90).phase, .recovery(1))
        XCTAssertEqual(plan.position(at: 90).remaining, 30)
        XCTAssertEqual(plan.position(at: 120).phase, .work(2))
        XCTAssertEqual(plan.position(at: 240).phase, .work(3))
        XCTAssertEqual(plan.position(at: 329.999).phase, .work(3))
        XCTAssertEqual(plan.position(at: 330).phase, .complete)
    }

    func testOddClockValuesNeverCrash() throws {
        let plan = try XCTUnwrap(RunIntervals(repetitions: 2, workSeconds: 60, recoverySeconds: 30, warmupSeconds: 120))
        XCTAssertEqual(plan.position(at: -5).phase, .warmup)
        XCTAssertEqual(plan.position(at: -5).remaining, 120)
        XCTAssertEqual(plan.position(at: .nan).phase, .complete)
        XCTAssertEqual(plan.position(at: .infinity).phase, .complete)
        let noWarmup = try XCTUnwrap(RunIntervals(repetitions: 2, workSeconds: 60, recoverySeconds: 30))
        XCTAssertEqual(noWarmup.position(at: -5).phase, .work(1))
    }

    private func defaults() -> UserDefaults {
        let name = "RunIntervalsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testSavedPlanIsNilWhenIntervalsAreOff() {
        XCTAssertNil(RunIntervals.saved(in: defaults()))
    }

    func testSavedPlanMatchesRunSettingsDefaultsAndValues() throws {
        let store = defaults()
        store.set(true, forKey: "intervalsEnabled")
        // Run Settings' own defaults when nothing else is saved: 6 × 2:00 run, 1:00 walk.
        let fallback = try XCTUnwrap(RunIntervals.saved(in: store))
        XCTAssertEqual(fallback, RunIntervals(repetitions: 6, workSeconds: 120, recoverySeconds: 60))
        store.set(2, forKey: "intervalRepetitions")
        store.set(525, forKey: "intervalWorkSeconds")
        store.set(120, forKey: "intervalRecoverySeconds")
        store.set(300, forKey: "intervalWarmupSeconds")
        store.set(300, forKey: "intervalCooldownSeconds")
        XCTAssertEqual(RunIntervals.saved(in: store),
                       RunIntervals(repetitions: 2, workSeconds: 525, recoverySeconds: 120,
                                    warmupSeconds: 300, cooldownSeconds: 300))
    }
}
