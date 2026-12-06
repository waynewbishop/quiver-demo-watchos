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

/// The Quiver release that scores new watch runs, iPhone estimates, and synced records. Records keep
/// the version they were scored with, so changing this labels new scores only.
nonisolated enum TESScoring {
    static let version = "1.8.0"
}

/// One complete set of TES inputs. Live capture, recovery, replay, and imports all score through it.
nonisolated struct EffortFrame: Codable, Equatable, Sendable {
    let date: Date
    let heartRate: Double
    let pace: Double
    let cadence: Double
    let grade: Double
    let verticalOscillation: Double
    let altitude: Double
    let heartRateTrust: Double
    let beginsSegment: Bool

    /// Decides where scoring segments begin so gaps advance the wall clock only.
    struct Clock: Sendable {
        static let maximumGap: TimeInterval = 5
        private var last: Date?

        /// Reports whether a frame at this date must start a new segment, and records it.
        mutating func beginsSegment(at date: Date) -> Bool {
            defer { last = date }
            guard let last else { return true }
            let gap = date.timeIntervalSince(last)
            return gap <= 0 || gap > Self.maximumGap
        }

        /// Forces the next frame to start a new segment after a pause or a missing reading.
        mutating func breakSegment() {
            last = nil
        }
    }

    /// Records the frame and returns the active seconds TES charged for it.
    @discardableResult
    func record(in scorer: inout TrueEffortScore) -> TimeInterval {
        if beginsSegment, scorer.sampleCount > 0 {
            scorer.pause()
            scorer.resume()
        }
        let before = scorer.timerTime
        scorer.record(heartRate: heartRate, pace: pace, cadence: cadence, grade: grade,
                      verticalOscillation: verticalOscillation, altitude: altitude, at: date,
                      hrTrust: heartRateTrust)
        return scorer.timerTime - before
    }

    /// Records the frame and returns a chart sample covering the time TES actually scored.
    func sample(in scorer: inout TrueEffortScore) -> RunEffortRecord.Sample? {
        let duration = record(in: &scorer)
        guard duration > 0, let effort = scorer.currentEffort else { return nil }
        return RunEffortRecord.Sample(
            date: date, duration: duration, effort: effort.label, grade: grade, heartRate: heartRate,
            expectedHeartRate: scorer.currentResidual.map { heartRate - $0 }
        )
    }
}
