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

/// The completed workout and the effort samples used in its summary.
struct RunSummary: Codable, Equatable, Sendable {
    struct EffortSample: Codable, Equatable, Sendable {
        let activeSeconds: TimeInterval
        let duration: TimeInterval
        let grade: Double
        let effort: EffortClass
        /// Whether the runner was walking, by Quiver's walking gate. nil in samples saved before Rehab Mode.
        var walking: Bool? = nil
    }

    let date: Date
    let seconds: TimeInterval
    let meters: Double
    let result: TESResult?
    let scoredSeconds: TimeInterval?
    let indoor: Bool?
    let timeline: [EffortSample]?
    let elevationMeters: Double?
    /// Load split, cadence and steep descent time. nil in summaries saved before Rehab Mode.
    var rehab: RehabSummary? = nil
    /// Averages of the signals TES scored, for the summary. nil in summaries saved before this existed.
    var inputs: InputAverages? = nil
    /// Heart rate against expected every 10 s across the run, for the summary chart.
    var residualTrace: [RunRecorder.ResidualPoint]? = nil

    /// Time-weighted averages of every frame TES scored, walk breaks included, as TES saw them.
    struct InputAverages: Codable, Equatable, Sendable {
        let heartRate: Double
        /// Minutes per kilometre.
        let pace: Double
        let cadence: Double
        let grade: Double
        /// Centimetres.
        let verticalOscillation: Double

        /// Weights each frame by the time until the next, skipping gaps that start a new segment.
        static func from(_ frames: [EffortFrame]) -> InputAverages? {
            var seconds = 0.0, heartRate = 0.0, pace = 0.0, cadence = 0.0, grade = 0.0, oscillation = 0.0
            for (frame, next) in zip(frames, frames.dropFirst()) where !next.beginsSegment {
                let dt = next.date.timeIntervalSince(frame.date)
                guard dt > 0, dt <= EffortFrame.Clock.maximumGap else { continue }
                seconds += dt
                heartRate += frame.heartRate * dt
                pace += frame.pace * dt
                cadence += frame.cadence * dt
                grade += frame.grade * dt
                oscillation += frame.verticalOscillation * dt
            }
            guard seconds > 0 else { return nil }
            return InputAverages(heartRate: heartRate / seconds, pace: pace / seconds, cadence: cadence / seconds,
                                 grade: grade / seconds, verticalOscillation: oscillation / seconds)
        }
    }

    /// Time classified as Hard while the recorded grade was at or below −3%.
    var hardDownhillSeconds: TimeInterval {
        guard indoor == false, let timeline else { return 0 }
        return timeline.reduce(0) { total, sample in
            sample.effort == .hard && sample.grade <= -3 ? total + sample.duration : total
        }
    }
}
