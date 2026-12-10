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

/// The Rehab options a run starts with. Onboarding, Run Settings and the recorder share them through
/// UserDefaults, so the keys below are also the views' AppStorage keys.
nonisolated struct RehabSettings: Codable, Equatable, Sendable {
    nonisolated enum Key {
        static let enabled = "rehabEnabled"
        static let cadenceLow = "rehabCadenceLow"
        static let cadenceHigh = "rehabCadenceHigh"
        static let cadenceManual = "rehabCadenceManual"
        static let loadCap = "rehabLoadCap"
        static let cadenceTaps = "rehabCadenceTaps"
        static let driftAlert = "rehabDriftAlert"
    }

    /// Steps a minute either side of the target's centre.
    static let targetHalfWidth = 4
    /// Steps a minute beyond the target that still count as close: shown in yellow, and no tap.
    static let closeMargin = 3
    static let defaultLoadCap = 25

    var enabled: Bool
    var cadenceTarget: ClosedRange<Int>?
    var loadCap: Int?
    var cadenceTaps: Bool
    var driftAlert: Bool

    static let off = RehabSettings(enabled: false, cadenceTarget: nil, loadCap: nil, cadenceTaps: false, driftAlert: false)

    /// Where a running cadence sits against the target: inside it, close to it, or beyond the close zone.
    nonisolated enum Zone: Equatable, Sendable { case inTarget, close, low, high }

    static func zone(of cadence: Double, target: ClosedRange<Int>) -> Zone {
        if cadence >= Double(target.lowerBound) && cadence <= Double(target.upperBound) { return .inTarget }
        if cadence >= Double(target.lowerBound - closeMargin) && cadence <= Double(target.upperBound + closeMargin) { return .close }
        return cadence < Double(target.lowerBound) ? .low : .high
    }

    /// Reads the saved options, filling in the defaults Run Settings shows before anything is saved.
    static func load(from defaults: UserDefaults = .standard) -> RehabSettings {
        let low = defaults.integer(forKey: Key.cadenceLow)
        let high = defaults.integer(forKey: Key.cadenceHigh)
        let cap = defaults.object(forKey: Key.loadCap) as? Int ?? defaultLoadCap
        return RehabSettings(
            enabled: defaults.bool(forKey: Key.enabled),
            cadenceTarget: low > 0 && high >= low ? low...high : nil,
            loadCap: cap > 0 ? cap : nil,
            cadenceTaps: defaults.object(forKey: Key.cadenceTaps) as? Bool ?? true,
            driftAlert: defaults.object(forKey: Key.driftAlert) as? Bool ?? true)
    }

    /// The automatic target after a run: set from the first run's running cadence, then moved halfway
    /// toward each new run's, so one unusual run shifts it only a little.
    static func nextCadenceTarget(current: ClosedRange<Int>?, runningCadence: Double) -> ClosedRange<Int> {
        let centre = current.map { range in (Double(range.lowerBound + range.upperBound) / 2 + runningCadence) / 2 } ?? runningCadence
        let middle = Int(centre.rounded())
        return (middle - targetHalfWidth)...(middle + targetHalfWidth)
    }

    /// Saves an automatic target. A target the runner set by hand is left alone.
    static func saveAutomaticTarget(_ target: ClosedRange<Int>, to defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: Key.cadenceManual) else { return }
        defaults.set(target.lowerBound, forKey: Key.cadenceLow)
        defaults.set(target.upperBound, forKey: Key.cadenceHigh)
    }
}
