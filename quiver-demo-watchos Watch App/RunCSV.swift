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

import CoreTransferable
import Foundation
import Quiver
import UniformTypeIdentifiers

/// A runner-initiated export of the accepted TES inputs and independent session RPE.
struct RunCSV: Transferable {
    let summary: RunSummary
    let replay: RunReplay
    let rating: Int?

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { recording in
            recording.data()
        }
        .suggestedFileName { _ in "TES-Field-Recording.csv" }
    }

    func data() -> Data {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        let workout = formatter.string(from: summary.date)
        let score = summary.result.map { String($0.adjusted) } ?? ""
        let active = summary.scoredSeconds.map { String($0) } ?? ""
        let session = [workout, replay.version, replay.indoor ? "indoor" : "outdoor",
                       String(summary.seconds), active, score, rating.map { String($0) } ?? ""]
        let columns = [
            "workout_started_at", "quiver_version", "location_type", "workout_active_seconds",
            "scored_active_seconds", "tes", "session_rpe", "sample_at", "heart_rate_bpm",
            "pace_min_per_km", "cadence_steps_per_min", "grade_percent", "vertical_oscillation_cm",
            "altitude_m", "hr_trust", "begins_segment"
        ]
        var rows = [columns.joined(separator: ",")]
        rows.reserveCapacity(replay.frames.count + 1)
        for frame in replay.frames {
            let values = [formatter.string(from: frame.date), String(frame.heartRate), String(frame.pace),
                          String(frame.cadence), String(frame.grade), String(frame.verticalOscillation),
                          String(frame.altitude), String(frame.heartRateTrust), frame.beginsSegment ? "true" : "false"]
            rows.append((session + values).joined(separator: ","))
        }
        if replay.frames.isEmpty {
            rows.append((session + Array(repeating: "", count: 9)).joined(separator: ","))
        }
        return Data((rows.joined(separator: "\r\n") + "\r\n").utf8)
    }
}
