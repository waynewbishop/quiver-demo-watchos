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

/// Elevation gain feeds the summary and the workout saved to Health (and from there Strava).
@MainActor
final class ElevationGainTests: XCTestCase {
    private func gain(_ altitudes: [Double]) -> ElevationGain {
        var gain = ElevationGain()
        altitudes.forEach { gain.record(altitude: $0) }
        return gain
    }

    func testFirstReadingStartsAtZero() {
        XCTAssertEqual(gain([100]).meters, 0)
        XCTAssertNil(ElevationGain().meters)
    }

    func testRisesUnderSixMetresAreNotCounted() {
        XCTAssertEqual(gain([100, 103, 105.9]).meters, 0)
        XCTAssertEqual(gain([100, 103, 106]).meters, 6)
    }

    func testASteadyClimbCountsEveryMetreOnce() {
        XCTAssertEqual(gain([100, 102, 104, 106, 108, 110]).meters, 10)
    }

    func testGPSNoiseAroundOneHeightAddsNothing() {
        XCTAssertEqual(gain([100, 103, 100, 103, 100, 103]).meters, 0)
    }

    func testADescentResetsSoTheNextClimbCountsFromItsBottom() {
        XCTAssertEqual(gain([100, 110, 104, 112]).meters, 18)
    }

    func testAPauseDoesNotChargeTheHeightChangedWhileStopped() {
        var gain = gain([100, 110])
        gain.beginSegment()
        gain.record(altitude: 150)
        gain.record(altitude: 152)
        XCTAssertEqual(gain.meters, 10)
    }

    func testNonFiniteAltitudesAreIgnored() {
        XCTAssertNil(gain([.nan]).meters)
        XCTAssertEqual(gain([100, .infinity, 110]).meters, 10)
    }
}
