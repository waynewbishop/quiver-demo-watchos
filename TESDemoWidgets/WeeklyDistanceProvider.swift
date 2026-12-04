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

struct WeeklyDistanceProvider: TimelineProvider {
    struct Entry: TimelineEntry {
        let date: Date
        let meters: Double
        let metric: Bool
    }

    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, meters: 45_000, metric: true)
    }

    func getSnapshot(in context: Context, completion: (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : currentEntry(at: .now))
    }

    func getTimeline(in context: Context, completion: (Timeline<Entry>) -> Void) {
        let now = Date.now
        let entry = currentEntry(at: now)
        guard let nextWeek = Calendar.autoupdatingCurrent.dateInterval(of: .weekOfYear, for: now)?.end else {
            completion(Timeline(entries: [entry], policy: .never))
            return
        }
        let reset = Entry(date: nextWeek, meters: 0, metric: entry.metric)
        completion(Timeline(entries: [entry, reset], policy: .after(nextWeek)))
    }

    private func currentEntry(at date: Date) -> Entry {
        let defaults = UserDefaults(suiteName: RunGlance.suite)
        let cached = defaults?.data(forKey: WeeklyDistance.storageKey).flatMap {
            try? PropertyListDecoder().decode(WeeklyDistance.self, from: $0)
        }
        let metric = defaults?.object(forKey: RunGlance.unitsKey) as? Bool
            ?? (Locale.current.measurementSystem == .metric)
        return Entry(date: date, meters: cached?.distance(at: date) ?? 0, metric: metric)
    }
}
