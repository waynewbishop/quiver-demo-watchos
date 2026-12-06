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

final class RunCSVTests: XCTestCase {
    @MainActor
    func testCSVIncludesRPEAndInputsWithoutCoordinates() throws {
        let date = Date(timeIntervalSince1970: 0)
        let summary = RunSummary(date: date, seconds: 80, meters: 300, result: nil,
                                 scoredSeconds: 0, indoor: false, timeline: nil, elevationMeters: nil)
        var scorer = TrueEffortScore()
        var replay = RunReplay(version: TESScoring.version, startingModel: scorer, indoor: false)
        let frame = RunReplay.Frame(date: date, heartRate: 132, pace: 5, cadence: 160,
                                    grade: -4, verticalOscillation: 8, altitude: 100,
                                    heartRateTrust: 1, beginsSegment: true)
        replay.append(frame, to: &scorer)

        let csv = String(decoding: RunCSV(summary: summary, replay: replay, rating: 7).data(), as: UTF8.self)
        let lines = csv.components(separatedBy: "\r\n")
        let columns = try XCTUnwrap(lines.first).components(separatedBy: ",")
        let fields = try XCTUnwrap(lines.dropFirst().first).components(separatedBy: ",")
        XCTAssertEqual(columns.count, fields.count)
        let values = Dictionary(uniqueKeysWithValues: zip(columns, fields))
        XCTAssertEqual(values["session_rpe"], "7")
        XCTAssertEqual(values["grade_percent"], "-4.0")
        XCTAssertEqual(values["altitude_m"], "100.0")
        XCTAssertEqual(values["heart_rate_bpm"], "132.0")
        XCTAssertNil(values["latitude"])
        XCTAssertNil(values["longitude"])
    }
}
