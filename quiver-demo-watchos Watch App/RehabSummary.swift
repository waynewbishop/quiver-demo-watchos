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

/// What a finished run did for Rehab: its load split, cadence, steep descent time and what changes next time.
nonisolated struct RehabSummary: Codable, Equatable, Sendable {
    let runningLoad: Double
    let walkingLoad: Double
    /// The cap the run started with, when Rehab Mode was on.
    let loadCap: Int?
    /// Share of running time inside the cadence target, when the run had one.
    let inTargetFraction: Double?
    /// Time-weighted cadence over running time, walk breaks left out.
    let runningCadence: Double?
    /// Running time on a descent steep and fast enough to load the legs, whatever band TES gave it.
    let steepDescentSeconds: TimeInterval
    /// The automatic cadence target this run set for the next one, if it changed it.
    let nextCadenceTarget: ClosedRange<Int>?
    /// Runs in the heart-rate baseline after this one.
    let baselineRuns: Int

    /// Descent speed, in metres an hour, from which running time counts as steep descent. A terrain
    /// measure only: Quiver 1.8.0 can still classify that time as Easy.
    static let steepDescentVerticalSpeed = 500.0
    /// Running time a run needs before it can move the automatic cadence target.
    static let minimumRunningSecondsForTarget: TimeInterval = 180

    /// Metres of height lost an hour on a descent, from a signed grade in percent and pace in min/km.
    static func descentVerticalSpeed(grade: Double, pace: Double) -> Double? {
        guard grade < 0, pace > 0 else { return nil }
        return abs(grade) * 600 / pace
    }

    /// Splits the final score between running and walking in proportion to each one's raw load, so the
    /// two add up to the score the summary shows. Each scored interval counts by the walking gate, so an
    /// uphill walk Quiver classifies as Threshold still counts as walking. Samples saved without that flag
    /// fall back to their band, with Recovery as walking.
    static func loadSplit(_ result: TESResult, timeline: [RunSummary.EffortSample]) -> (running: Double, walking: Double) {
        guard result.raw > 0 else { return (0, 0) }
        let walkingWeighted = timeline.reduce(0.0) { total, sample in
            sample.walking ?? (sample.effort == .recovery) ? total + sample.effort.weight * sample.duration : total
        }
        let walking = result.adjusted * min(1, 100 * walkingWeighted / 2700 / result.raw)
        return (result.adjusted - walking, walking)
    }

    nonisolated struct FrameStats: Equatable, Sendable {
        var runningSeconds: TimeInterval = 0
        var inTargetSeconds: TimeInterval = 0
        var cadenceSeconds = 0.0
        var steepDescentSeconds: TimeInterval = 0

        var runningCadence: Double? { runningSeconds > 0 ? cadenceSeconds / runningSeconds : nil }
    }

    /// Weights each running frame by the time until the next one, skipping gaps that start a new segment.
    static func frameStats(_ frames: [EffortFrame], target: ClosedRange<Int>?, indoor: Bool) -> FrameStats {
        var stats = FrameStats()
        let band = target.map { Double($0.lowerBound)...Double($0.upperBound) }
        for (frame, next) in zip(frames, frames.dropFirst()) where !next.beginsSegment {
            let seconds = next.date.timeIntervalSince(frame.date)
            guard seconds > 0, seconds <= EffortFrame.Clock.maximumGap,
                  !RehabMonitor.isWalking(cadence: frame.cadence, pace: frame.pace) else { continue }
            stats.runningSeconds += seconds
            stats.cadenceSeconds += frame.cadence * seconds
            if let band, band.contains(frame.cadence) { stats.inTargetSeconds += seconds }
            if !indoor, let speed = descentVerticalSpeed(grade: frame.grade, pace: frame.pace),
               speed >= steepDescentVerticalSpeed {
                stats.steepDescentSeconds += seconds
            }
        }
        return stats
    }
}
