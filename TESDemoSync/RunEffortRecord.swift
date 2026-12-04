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

/// The score and chart data associated with a HealthKit workout.
struct RunEffortRecord: Codable, Equatable, Sendable {
    static let workoutIdentifierKey = "TESDemoRunIdentifier"

    /// Reads the current identifier and the key used by earlier builds.
    static func workoutIdentifier(in metadata: [String: Any]?) -> UUID? {
        let value = (metadata?[workoutIdentifierKey] ?? metadata?["CoquilleRunIdentifier"]) as? String
        return value.flatMap(UUID.init(uuidString:))
    }

    struct Sample: Codable, Equatable, Sendable {
        let date: Date
        let duration: TimeInterval
        let effort: String
        let grade: Double
        let heartRate: Double
        let expectedHeartRate: Double?
    }

    let identifier: UUID
    let version: String
    let score: Double
    let samples: [Sample]

    nonisolated static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "RunEffort")
    }
}
