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

/// A run–walk session driven by the HealthKit active clock: an optional warm-up walk, run and walk blocks
/// repeated, then an optional cool-down walk.
nonisolated struct RunIntervals: Codable, Equatable, Sendable {
    nonisolated enum Phase: Equatable, Sendable {
        case warmup, work(Int), recovery(Int), cooldown, complete
    }

    nonisolated struct Position: Equatable, Sendable {
        let phase: Phase
        let remaining: TimeInterval
    }

    let repetitions: Int
    let workSeconds: TimeInterval
    let recoverySeconds: TimeInterval
    let warmupSeconds: TimeInterval
    let cooldownSeconds: TimeInterval

    init?(repetitions: Int, workSeconds: TimeInterval, recoverySeconds: TimeInterval,
          warmupSeconds: TimeInterval = 0, cooldownSeconds: TimeInterval = 0) {
        guard (1...20).contains(repetitions), workSeconds > 0, recoverySeconds > 0,
              warmupSeconds >= 0, cooldownSeconds >= 0,
              (warmupSeconds + workSeconds + recoverySeconds + cooldownSeconds).isFinite else { return nil }
        self.repetitions = repetitions
        self.workSeconds = workSeconds
        self.recoverySeconds = recoverySeconds
        self.warmupSeconds = warmupSeconds
        self.cooldownSeconds = cooldownSeconds
    }

    /// The plan Run Settings describes, or nil when run–walk intervals are off. Same keys and defaults as
    /// the Run Settings screen, so a run started from the Action button matches one started on screen.
    static func saved(in defaults: UserDefaults = .standard) -> RunIntervals? {
        guard defaults.bool(forKey: "intervalsEnabled") else { return nil }
        func value(_ key: String, _ fallback: Int) -> Int { defaults.object(forKey: key) as? Int ?? fallback }
        return RunIntervals(repetitions: value("intervalRepetitions", 6),
                            workSeconds: Double(value("intervalWorkSeconds", 120)),
                            recoverySeconds: Double(value("intervalRecoverySeconds", 60)),
                            warmupSeconds: Double(value("intervalWarmupSeconds", 0)),
                            cooldownSeconds: Double(value("intervalCooldownSeconds", 0)))
    }

    /// The whole session, warm-up and cool-down included. The last run block has no walk after it.
    var totalSeconds: TimeInterval {
        warmupSeconds + Double(repetitions - 1) * (workSeconds + recoverySeconds) + workSeconds + cooldownSeconds
    }

    /// Minutes of running across all the run blocks.
    var runningSeconds: TimeInterval { Double(repetitions) * workSeconds }

    /// Finds the active phase without accumulating timer drift.
    func position(at seconds: TimeInterval) -> Position {
        guard seconds.isFinite else { return Position(phase: .complete, remaining: 0) }
        let elapsed = max(0, seconds)
        if elapsed < warmupSeconds {
            return Position(phase: .warmup, remaining: warmupSeconds - elapsed)
        }
        let cycle = workSeconds + recoverySeconds
        let blocks = elapsed - warmupSeconds
        let finish = Double(repetitions - 1) * cycle + workSeconds
        if blocks >= finish {
            let intoCooldown = blocks - finish
            return intoCooldown < cooldownSeconds
                ? Position(phase: .cooldown, remaining: cooldownSeconds - intoCooldown)
                : Position(phase: .complete, remaining: 0)
        }
        let repetition = Int(blocks / cycle) + 1
        let position = blocks.truncatingRemainder(dividingBy: cycle)
        if position < workSeconds {
            return Position(phase: .work(repetition), remaining: workSeconds - position)
        }
        return Position(phase: .recovery(repetition), remaining: cycle - position)
    }

    // Checkpoints written before warm-up and cool-down existed have neither; read them as zero.
    private enum CodingKeys: String, CodingKey {
        case repetitions, workSeconds, recoverySeconds, warmupSeconds, cooldownSeconds
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        repetitions = try c.decode(Int.self, forKey: .repetitions)
        workSeconds = try c.decode(TimeInterval.self, forKey: .workSeconds)
        recoverySeconds = try c.decode(TimeInterval.self, forKey: .recoverySeconds)
        warmupSeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .warmupSeconds) ?? 0
        cooldownSeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .cooldownSeconds) ?? 0
    }
}
