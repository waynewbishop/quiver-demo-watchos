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

import CoreLocation
import Foundation
import XCTest
@testable import TESDemoWatch

final class RouteGradeTests: XCTestCase {
    func testSmoothingPreservesDownhillSignDespiteMeasurementNoise() throws {
        let route = points { index in
            let noise = [0.0, 2, -2, 1, -1]
            return 100 - Double(index) * 0.4 + noise[index % noise.count]
        }
        let last = try XCTUnwrap(route.last)
        let estimate = try XCTUnwrap(RouteGrade.estimate(at: last.timestamp, along: route[...]))
        XCTAssertTrue((-6 ... -4).contains(estimate.grade))
    }

    func testShortAndStaleRoutesHaveNoGrade() throws {
        let route = points { _ in 100 }
        let last = try XCTUnwrap(route.last)
        XCTAssertNil(RouteGrade.estimate(at: last.timestamp, along: route.suffix(3)))
        XCTAssertNil(RouteGrade.estimate(at: last.timestamp.addingTimeInterval(8), along: route[...]))
    }

    private func points(altitude: (Int) -> Double) -> [CLLocation] {
        (0..<25).map { index in
            CLLocation(coordinate: CLLocationCoordinate2D(latitude: Double(index) * 0.000072, longitude: 0),
                       altitude: altitude(index), horizontalAccuracy: 3, verticalAccuracy: 5,
                       timestamp: Date(timeIntervalSinceReferenceDate: Double(index)))
        }
    }
}
