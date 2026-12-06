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
    }

    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, run: RunGlance(date: .now, meters: 8200, score: 68),
              rehab: RehabGlance(date: .now, load: 24, cap: 25, cadence: 162, inTarget: 0.81),
              metric: true)
    }

    func getSnapshot(in context: Context, completion: (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : currentEntry())
    }

    func getTimeline(in context: Context, completion: (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [currentEntry()], policy: .never))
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
