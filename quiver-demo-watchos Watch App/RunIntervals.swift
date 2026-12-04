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

/// A repeating timed workout driven by the HealthKit active clock.
struct RunIntervals: Codable, Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case work(Int), recovery(Int), complete
    }

    struct Position: Equatable, Sendable {
        let phase: Phase
        let remaining: TimeInterval
    }

    let repetitions: Int
    let workSeconds: TimeInterval
    let recoverySeconds: TimeInterval

    init?(repetitions: Int, workSeconds: TimeInterval, recoverySeconds: TimeInterval) {
        guard (1...20).contains(repetitions), workSeconds > 0, recoverySeconds > 0,
              (workSeconds + recoverySeconds).isFinite else { return nil }
        self.repetitions = repetitions
        self.workSeconds = workSeconds
        self.recoverySeconds = recoverySeconds
    }

    /// Finds the active phase without accumulating timer drift.
    func position(at seconds: TimeInterval) -> Position {
        let cycle = workSeconds + recoverySeconds
        let finish = Double(repetitions - 1) * cycle + workSeconds
        guard seconds.isFinite, seconds < finish else { return Position(phase: .complete, remaining: 0) }
        let elapsed = max(0, seconds)
        let repetition = Int(elapsed / cycle) + 1
        let position = elapsed.truncatingRemainder(dividingBy: cycle)
        if position < workSeconds {
            return Position(phase: .work(repetition), remaining: workSeconds - position)
        }
        return Position(phase: .recovery(repetition), remaining: cycle - position)
    }
}
