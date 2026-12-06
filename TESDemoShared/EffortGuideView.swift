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

import SwiftUI

/// Explains the score and heart-rate comparison in terms runners see in the app.
struct EffortGuideView: View {
    var baselineStatus: String? = nil
    var baselineEquation: String? = nil
    /// Adds the Rehab Load section, for the watch's Run Settings.
    var showsRehab = false

    var body: some View {
        List {
            Section("True Effort Score") {
                Text("Your score combines how long you ran with how hard each part of the run was. Steep descents can register as hard effort even when heart rate is lower.")
                Text("Changes in effort, repeated surges, and time on feet can raise the final score.")
            }
            Section("Score Ranges") {
                ForEach(ScoreRange.allCases, id: \.self) { range in
                    VStack(alignment: .leading) {
                        Text(range.rawValue).font(.headline)
                        Text(range.meaning).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if showsRehab {
                Section("Rehab Load") {
                    Text("Load is your live True Effort Score. Walking counts a tenth as much as easy running, so the load bar follows your running.")
                    Text("A steep downhill counts as Tempo or Hard even when your heart rate stays low, because braking loads the legs.")
                    Text("The cap is yours to set in Run Settings. The watch taps at 90% and at the cap, and never ends the run for you.")
                }
            }
            Section("Heart Rate Comparison") {
                if let baselineStatus { Text(baselineStatus).font(.headline) }
                Text("Expected heart rate comes from your recent outdoor runs. A gap between recorded and expected heart rate tells you how your response differed from usual for the same workload.")
                if let baselineEquation {
                    Text(baselineEquation).font(.footnote.monospaced())
                }
            }
            Section("Sensor Coverage") {
                Text("TES needs heart rate, pace, cadence, vertical oscillation, grade, and altitude. A workout can be saved to Health even if there isn’t enough data to calculate TES.")
            }
            Section("Disclaimer") {
                Text("True Effort Score is an experimental model for training analysis, research, and education. It isn’t a medical device and doesn’t provide medical advice. Scores, heart-rate comparisons, and effort labels describe patterns in recorded data and may be inaccurate. Consult a qualified healthcare professional before starting or changing a training program.")
                    .font(.footnote)
            }
        }
        .navigationTitle("About TES")
    }
}
