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
import Quiver

/// Estimates signed grade from a smoothed elevation window along the recorded route.
nonisolated enum RouteGrade {
    static func estimate(at date: Date, along points: ArraySlice<CLLocation>) -> (grade: Double, altitude: Double)? {
        guard let last = points.last, abs(date.timeIntervalSince(last.timestamp)) <= 6 else { return nil }
        let fixes = points.filter {
            (0...20).contains($0.horizontalAccuracy) && (0...15).contains($0.verticalAccuracy)
                && $0.altitude.isFinite && last.timestamp.timeIntervalSince($0.timestamp) <= 50
        }
        let window = 5
        guard fixes.count >= window * 2 else { return nil }
        let smooth = fixes.map(\.altitude).rollingMean(window: window)
        guard let altitude = smooth.last else { return nil }
        let offset = window / 2
        var distance = 0.0
        let latestCenter = fixes.count - 1 - offset
        for index in (offset..<latestCenter).reversed() {
            distance += fixes[index].distance(from: fixes[index + 1])
            if distance >= 35, index <= latestCenter - window {
                let earlier = smooth[index + offset]
                return (min(35, max(-35, 100 * (altitude - earlier) / distance)), altitude)
            }
        }
        return nil
    }
}
