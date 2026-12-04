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

/// Accumulates uphill changes while suppressing small reversals in GPS altitude.
struct ElevationGain: Codable, Equatable, Sendable {
    private(set) var meters: Double?
    private var reference: Double?
    private var peak: Double?
    private static let minimumChange = 6.0

    /// Starts the next segment without charging the altitude change across a pause.
    mutating func beginSegment() {
        reference = nil
        peak = nil
    }

    /// Records one accuracy-filtered altitude in meters.
    mutating func record(altitude: Double) {
        guard altitude.isFinite else { return }
        guard let reference, let peak else {
            self.reference = altitude
            self.peak = altitude
            meters = meters ?? 0
            return
        }
        if altitude <= peak - Self.minimumChange || (peak - reference < Self.minimumChange && altitude < reference) {
            self.reference = altitude
            self.peak = altitude
        } else if altitude > peak {
            let rise = altitude - reference
            if rise >= Self.minimumChange {
                let counted = peak - reference
                meters = (meters ?? 0) + rise - (counted >= Self.minimumChange ? counted : 0)
            }
            self.peak = altitude
        }
    }
}
