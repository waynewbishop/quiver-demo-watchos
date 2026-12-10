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
import WidgetKit

struct RunGlanceProvider: TimelineProvider {
    struct Entry: TimelineEntry {
        let date: Date
        let run: RunGlance?
        let rehab: RehabGlance?
        let metric: Bool
        /// High for three hours after a run, so the Smart Stack brings Last Run and Rehab Load up then.
        var relevance: TimelineEntryRelevance? = nil
    }

    /// How long after a run the Smart Stack should favour these widgets.
    static let freshFor: TimeInterval = 3 * 3600

    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, run: RunGlance(date: .now, meters: 8200, score: 68),
              rehab: RehabGlance(date: .now, load: 24, cap: 25, cadence: 162, inTarget: 0.81),
              metric: true)
    }

    func getSnapshot(in context: Context, completion: (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : currentEntry())
    }

    func getTimeline(in context: Context, completion: (Timeline<Entry>) -> Void) {
        let entry = currentEntry()
        let latest = [entry.run?.date, entry.rehab?.date].compactMap { $0 }.max()
        guard let latest, Date.now.timeIntervalSince(latest) < Self.freshFor else {
            completion(Timeline(entries: [entry], policy: .never))
            return
        }
        // Promoted now, then an identical entry with no promotion once the run is three hours old.
        let fadeAt = latest.addingTimeInterval(Self.freshFor)
        var fresh = entry
        fresh.relevance = TimelineEntryRelevance(score: 100, duration: fadeAt.timeIntervalSinceNow)
        var stale = entry
        stale.relevance = TimelineEntryRelevance(score: 0)
        completion(Timeline(entries: [fresh, Entry(date: fadeAt, run: stale.run, rehab: stale.rehab,
                                                   metric: stale.metric, relevance: stale.relevance)],
                            policy: .never))
    }

    private func currentEntry() -> Entry {
        let defaults = UserDefaults(suiteName: RunGlance.suite)
        let run = defaults?.data(forKey: RunGlance.storageKey).flatMap {
            try? PropertyListDecoder().decode(RunGlance.self, from: $0)
        }
        let rehab = defaults?.data(forKey: RehabGlance.storageKey).flatMap {
            try? PropertyListDecoder().decode(RehabGlance.self, from: $0)
        }
        let metric = defaults?.object(forKey: RunGlance.unitsKey) as? Bool
            ?? (Locale.current.measurementSystem == .metric)
        return Entry(date: .now, run: run, rehab: rehab, metric: metric)
    }
}
