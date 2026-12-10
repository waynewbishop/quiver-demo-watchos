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

import AppIntents
import Foundation

// Apple Watch Ultra Action button. After choosing Settings › Action Button › Workout › TES Demo:
// • first press starts a run (outdoor or indoor, picked in that settings screen),
// • a press during the run does what Run Settings › Action Button says (Mark Lap or Pause),
// • pressing it together with the side button pauses or resumes, as in Apple's Workout app.
// Apple requires these intents in the watch app itself, not an App Intents extension.

/// What a press of the Action button does during a run.
enum ActionButtonPress: String, CaseIterable {
    case lap, pause

    static let key = "actionButtonPress"
    static let fallback = ActionButtonPress.lap

    static var saved: ActionButtonPress {
        UserDefaults.standard.string(forKey: key).flatMap(ActionButtonPress.init(rawValue:)) ?? fallback
    }

    var title: String { self == .lap ? "Mark Lap" : "Pause" }
}

enum TESWorkout: String, AppEnum {
    case outdoorRun, indoorRun

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Run"
    static let caseDisplayRepresentations: [TESWorkout: DisplayRepresentation] = [
        .outdoorRun: DisplayRepresentation(title: "Outdoor Run", subtitle: "TES with GPS grade"),
        .indoorRun: DisplayRepresentation(title: "Indoor Run", subtitle: "Treadmill")
    ]
}

/// First press: starts a run with the run–walk intervals and Rehab options from Run Settings.
struct StartRunIntent: StartWorkoutIntent {
    static let title: LocalizedStringResource = "Start Run"
    static let suggestedWorkouts: [StartRunIntent] = [StartRunIntent(style: .outdoorRun), StartRunIntent(style: .indoorRun)]

    @Parameter(title: "Run")
    var workoutStyle: TESWorkout

    init() {
        workoutStyle = .outdoorRun
    }

    var displayRepresentation: DisplayRepresentation {
        TESWorkout.caseDisplayRepresentations[workoutStyle] ?? DisplayRepresentation(title: "Run")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let run = RunRecorder.shared
        // A press while a run is already going is handled by the donated next action, not here.
        guard run.phase == .ready || run.phase == .finished else { return .result() }
        await run.start(indoor: workoutStyle == .indoorRun, intervals: RunIntervals.saved(),
                        rehab: RehabSettings.load())
        return .result()
    }
}

/// A press during the run, when Run Settings › Action Button is Mark Lap.
struct MarkLapIntent: AppIntent {
    static let title: LocalizedStringResource = "Mark Lap"

    @MainActor
    func perform() async throws -> some IntentResult {
        RunRecorder.shared.lap()
        return .result()
    }
}

/// A press during the run, when Run Settings › Action Button is Pause.
struct PauseOrResumeRunIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause or Resume Run"

    @MainActor
    func perform() async throws -> some IntentResult {
        RunRecorder.shared.pauseOrResume()
        return .result()
    }
}

/// Action button and side button together while running.
struct PauseRunIntent: PauseWorkoutIntent {
    static let title: LocalizedStringResource = "Pause Run"

    @MainActor
    func perform() async throws -> some IntentResult {
        if RunRecorder.shared.phase == .running { RunRecorder.shared.pauseOrResume() }
        return .result()
    }
}

/// Action button and side button together while paused.
struct ResumeRunIntent: ResumeWorkoutIntent {
    static let title: LocalizedStringResource = "Resume Run"

    @MainActor
    func perform() async throws -> some IntentResult {
        if RunRecorder.shared.phase == .paused { RunRecorder.shared.pauseOrResume() }
        return .result()
    }
}
