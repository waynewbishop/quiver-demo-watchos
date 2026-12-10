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
}
