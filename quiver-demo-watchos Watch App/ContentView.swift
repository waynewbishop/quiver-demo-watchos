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

import Quiver
import SwiftUI
import WidgetKit

struct ContentView: View {
    let run: RunRecorder
    @AppStorage("latestRunFeeling") private var latestRunFeeling = Data()
    @AppStorage("distanceUnits") private var units = Locale.current.measurementSystem == .metric
    @AppStorage("lastRunWasIndoor") private var lastRunWasIndoor = false
    @AppStorage("intervalsEnabled") private var intervalsEnabled = false
    @AppStorage("intervalRepetitions") private var intervalRepetitions = 6
    @AppStorage("intervalWorkSeconds") private var intervalWorkSeconds = 120
    @AppStorage("intervalRecoverySeconds") private var intervalRecoverySeconds = 60
    @AppStorage("primaryPace") private var primaryPace = PaceDisplay.current
    @AppStorage("onboardingComplete") private var onboardingComplete = false
    @AppStorage(RehabSettings.Key.enabled) private var rehabEnabled = false
    @AppStorage(RehabSettings.Key.cadenceLow) private var cadenceLow = 0
    @AppStorage(RehabSettings.Key.cadenceHigh) private var cadenceHigh = 0
    @AppStorage(RehabSettings.Key.cadenceManual) private var cadenceManual = false
    @AppStorage(RehabSettings.Key.loadCap) private var loadCap = RehabSettings.defaultLoadCap
    @AppStorage(RehabSettings.Key.cadenceTaps) private var cadenceTaps = true
    @AppStorage(RehabSettings.Key.driftAlert) private var driftAlert = true
    @State private var showSensorCheck = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var page = 0
    @State private var showLastRun = false
    @State private var confirmEnd = false
    @State private var confirmDiscard = false

    private enum PaceDisplay: String, CaseIterable {
        case current, average, lap

        var title: String {
            switch self {
            case .current: "Current Pace"
            case .average: "Average Pace"
            case .lap: "Lap Pace"
            }
        }
    }

    /// What can cover the run pages: the sensor check as a run begins, or the load cap alert.
    private enum RunOverlay: Identifiable {
        case sensors
        case cap(RehabMonitor.CapLevel)

        var id: String {
            switch self {
            case .sensors: "sensors"
            case .cap(let level): "cap-\(level.rawValue)"
            }
        }
    }

    private var overlay: Binding<RunOverlay?> {
        Binding {
            if showSensorCheck { return .sensors }
            return run.capAlert.map { .cap($0) }
        } set: { value in
            guard value == nil else { return }
            showSensorCheck = false
            run.capAlert = nil
        }
    }

    private var displayedPace: Double? {
        switch primaryPace {
        case .current: run.pace
        case .average: averagePace(seconds: run.seconds, meters: run.meters)
        case .lap: averagePace(seconds: run.seconds - run.splitStart, meters: run.meters - run.splitStartMeters)
        }
    }

    var body: some View {
        Group {
            switch run.phase {
            case .ready:
                if onboardingComplete {
                    startScreen
                } else {
                    OnboardingView(run: run) { onboardingComplete = true }
                }
            case .starting: ProgressView("Starting run")
            case .running, .paused: workout
            case .saving: ProgressView("Saving run")
            case .saveFailed: saveFailure
            case .finished:
                if let summary = run.summary {
                    NavigationStack {
                        summaryScreen(summary)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { run.phase = .ready }
                                }
                            }
                    }
                }
            }
        }
        .onOpenURL { url in
            guard url.scheme == "tes-demo-run", run.phase == .ready || run.phase == .finished else { return }
            if url.host == "start" {
                showLastRun = false
                run.phase = .ready
            } else if url.host == "last", run.summary != nil {
                run.phase = .ready
                showLastRun = true
            }
        }
        .task(id: scenePhase) {
            if scenePhase == .active {
                RunEffortTransfer.shared.sendPending()
                await run.refreshWeeklyDistance()
            }
        }
        .onChange(of: units) { _, metric in
            UserDefaults(suiteName: RunGlance.suite)?.set(metric, forKey: RunGlance.unitsKey)
            WidgetCenter.shared.reloadTimelines(ofKind: "LastRun")
            WidgetCenter.shared.reloadTimelines(ofKind: "WeeklyDistance")
        }
        .alert("End run?", isPresented: $confirmEnd) {
            Button("End Run", role: .destructive) { run.finish() }
        }
        .alert("Discard this run?", isPresented: $confirmDiscard) {
            Button("Discard", role: .destructive) { run.discardAfterSaveFailure() }
        }
    }

    private var startScreen: some View {
        NavigationStack {
            List {
                startButton(indoor: lastRunWasIndoor)
                startButton(indoor: !lastRunWasIndoor)
                if rehabEnabled {
                    NavigationLink { runSettings } label: {
                        Text(rehabLine).font(.footnote).foregroundStyle(.tint)
                    }
                }
                if let message = run.message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
                if let summary = run.summary {
                    NavigationLink {
                        summaryScreen(summary)
                    } label: {
                        Label("Last Run", systemImage: "clock.arrow.circlepath")
                    }
                }
                NavigationLink {
                    runSettings
                } label: {
                    Label("Run Settings", systemImage: "gearshape")
                }
            }
            .navigationTitle("TES Demo")
            .navigationDestination(isPresented: $showLastRun) {
                if let summary = run.summary { summaryScreen(summary) }
            }
        }
    }

    private var runSettings: some View {
        Form {
            Toggle("Kilometers", isOn: $units)
            NavigationLink("About TES") {
                EffortGuideView(baselineStatus: run.baselineStatus,
                                baselineEquation: run.baselineEquation,
                                showsRehab: true)
            }
            Toggle("Timed Intervals", isOn: $intervalsEnabled)
            if intervalsEnabled {
                Stepper("Repeats: \(intervalRepetitions)", value: $intervalRepetitions, in: 1...20)
                Stepper("Work: \(intervalWorkSeconds) sec", value: $intervalWorkSeconds, in: 15...900, step: 15)
                Stepper("Recovery: \(intervalRecoverySeconds) sec", value: $intervalRecoverySeconds, in: 15...900, step: 15)
            }
            Picker("Primary Metric", selection: $primaryPace) {
                ForEach(PaceDisplay.allCases, id: \.self) { option in
                    Text(option.title).tag(option)
                }
            }
            Section("Rehab") {
                Toggle("Rehab Mode", isOn: $rehabEnabled)
                if rehabEnabled {
                    Stepper(cadenceTargetLabel, value: cadenceTargetCentre, in: 120...200)
                    if cadenceManual {
                        Button("Use Automatic Target") { cadenceManual = false }
                    }
                    Stepper("Load Cap: \(loadCap)", value: $loadCap, in: 5...140, step: 5)
                    Toggle("Cadence Taps", isOn: $cadenceTaps)
                    Toggle("Pace Drift Alert", isOn: $driftAlert)
                }
            }
        }
        .navigationTitle("Run Settings")
    }

    /// The Start list line under the start buttons: today's cap and cadence target.
    private var rehabLine: String {
        let cap = loadCap > 0 ? "cap \(loadCap)" : "no cap"
        let target = cadenceLow > 0 ? "\(cadenceLow)–\(cadenceHigh) spm" : "target after first run"
        return "Rehab · \(cap) · \(target)"
    }

    private var cadenceTargetLabel: String {
        cadenceLow > 0 ? "Cadence: \(cadenceLow)–\(cadenceHigh)" : "Cadence: Automatic"
    }

    /// Steps the target's centre; setting it by hand stops the automatic updates.
    private var cadenceTargetCentre: Binding<Int> {
        Binding {
            cadenceLow > 0 ? (cadenceLow + cadenceHigh) / 2 : 162
        } set: { centre in
            cadenceLow = centre - RehabSettings.targetHalfWidth
            cadenceHigh = centre + RehabSettings.targetHalfWidth
            cadenceManual = true
        }
    }

    private func startButton(indoor: Bool) -> some View {
        Button {
            let plan = intervalsEnabled ? RunIntervals(
                repetitions: intervalRepetitions, workSeconds: Double(intervalWorkSeconds),
                recoverySeconds: Double(intervalRecoverySeconds)
            ) : nil
            page = plan == nil ? 0 : 1
            Task {
                await run.start(indoor: indoor, intervals: plan, rehab: RehabSettings.load())
                if run.phase == .running {
                    lastRunWasIndoor = indoor
                    showSensorCheck = true
                }
            }
        } label: {
            Label(indoor ? "Indoor Run" : "Outdoor Run",
                  systemImage: indoor ? "figure.run.treadmill" : "figure.run")
        }
    }

    @ViewBuilder private func intervalHeading(_ interval: RunIntervals.Position) -> some View {
        switch interval.phase {
        case .work(let repetition):
            metric("Work \(repetition) of \(intervalRepetitions)", clock(interval.remaining.rounded(.up)))
        case .recovery(let repetition):
            metric("Recovery \(repetition) of \(intervalRepetitions)", clock(interval.remaining.rounded(.up)))
        case .complete:
            Label("Intervals Complete", systemImage: "checkmark.circle")
        }
    }

    private func averagePace(seconds: TimeInterval, meters: Double) -> Double? {
        guard seconds > 0, meters > 0 else { return nil }
        return seconds / 60 / (meters / 1000)
    }

    private var workout: some View {
        TabView(selection: $page) {
            VStack(alignment: .leading, spacing: 7) {
                Text(run.phase == .paused ? "Paused" : primaryPace.title)
                    .font(.caption).foregroundStyle(.secondary)
                Text(pace(displayedPace))
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.55)
                HStack {
                    Text(clock(run.seconds))
                    Spacer()
                    Text(distance(run.meters))
                }
                .font(.headline)
                HStack {
                    if let heartRate = run.heartRate {
                        Label("\(Int(heartRate.rounded())) bpm", systemImage: "heart.fill")
                    } else {
                        Label("— bpm", systemImage: "heart")
                    }
                    Spacer()
                    if let effort = run.effort { Text(effort.label).foregroundStyle(.tint) }
                }
                .font(.caption)
            }
            .monospacedDigit()
            .lineLimit(1)
            .padding(.horizontal, 8)
            .tag(0)

            if run.rehabSettings.enabled {
                RehabPageView(run: run, pace: pace, clock: clock, secondsPerPaceUnit: units ? 60 : 96.56064)
                    .tag(5)
            }

            VStack(alignment: .leading, spacing: 10) {
                if let interval = run.interval {
                    intervalHeading(interval)
                } else {
                    metric("Lap \(run.splitNumber)", clock(run.seconds - run.splitStart))
                }
                let lapDistance = run.meters - run.splitStartMeters
                let lapPace = averagePace(seconds: run.seconds - run.splitStart, meters: lapDistance)
                if let lapPace { metric("Lap Pace", pace(lapPace)) }
                if let lastSplit = run.lastSplit {
                    metric("Last Lap", run.lastSplitPace.map { pace($0) } ?? clock(lastSplit))
                }
                Button("Mark Lap", systemImage: "flag") { run.lap() }
                    .disabled(run.phase == .paused)
            }
            .padding(.horizontal, 8)
            .tag(1)

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Effort").font(.caption).foregroundStyle(.secondary)
                    Text(run.effort?.label ?? "—").font(.title3.weight(.semibold))
                }
                .accessibilityElement(children: .combine)
                if let score = run.liveScore {
                    metric("Live TES", score.formatted(.number.precision(.fractionLength(0))))
                }
                if let gap = run.liveResidual {
                    metric("HR vs. Expected", (gap >= 0 ? "+" : "") + gap.formatted(.number.precision(.fractionLength(0))) + " bpm")
                } else if run.heartRateMissing {
                    VStack(alignment: .leading, spacing: 2) {
                        metric("HR vs. Expected", "—")
                        Text("No heart rate · TES paused")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if let grade = run.grade {
                    metric("Grade", grade.formatted(.number.precision(.fractionLength(1))) + "%")
                }
                if let cadence = run.cadence {
                    metric("Cadence", "\(Int(cadence.rounded())) spm")
                }
                if run.effort == nil {
                    Text(run.phase == .paused ? "Run paused" : "Waiting for running data")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .tag(2)

            VStack(spacing: 8) {
                Button(run.phase == .paused ? "Resume" : "Pause",
                       systemImage: run.phase == .paused ? "play.fill" : "pause.fill") { run.pauseOrResume() }
                Button("End Run", systemImage: "stop.fill", role: .destructive) { confirmEnd = true }
            }
            .tag(3)
        }
        .tabViewStyle(.verticalPage)
        .fullScreenCover(item: overlay) { item in
            switch item {
            case .sensors:
                SensorCheckView(run: run) { showSensorCheck = false }
            case .cap(let level):
                CapAlertView(level: level, score: run.liveScore ?? 0, cap: run.rehabSettings.loadCap ?? 0,
                             minutesToCap: run.rehabStatus.minutesToCap) { run.capAlert = nil }
            }
        }
    }

    private var saveFailure: some View {
        ScrollView {
            VStack(spacing: 10) {
                Text(run.message ?? "Couldn’t save the run.").font(.footnote)
                Button("Try Again") { run.retrySave() }.buttonStyle(.borderedProminent)
                Button("Discard", role: .destructive) { confirmDiscard = true }
            }
        }
    }

    private func summaryScreen(_ summary: RunSummary) -> some View {
        List {
            Section {
                metric("Distance", distance(summary.meters))
                if let meters = summary.elevationMeters {
                    metric("Elevation Gain", elevation(meters))
                }
                metric("Time", clock(summary.seconds))
                metric("Average Pace", pace(summary.meters > 0 ? summary.seconds / 60 / (summary.meters / 1000) : nil))
            }
            if let rehab = summary.rehab, let result = summary.result {
                Section("Load") {
                    metric("Running Load", rehab.runningLoad.formatted(.number.precision(.fractionLength(1))))
                    metric("Walking Load", rehab.walkingLoad.formatted(.number.precision(.fractionLength(1))))
                    if let cap = rehab.loadCap {
                        metric("Cap Used", result.raw.formatted(.number.precision(.fractionLength(0))) + " of \(cap)")
                    }
                    if let share = rehab.inTargetFraction {
                        metric("In Cadence Target", share.formatted(.percent.precision(.fractionLength(0))))
                    }
                    if let cadence = rehab.runningCadence {
                        metric("Running Cadence", "\(Int(cadence.rounded())) spm")
                    }
                    if summary.indoor == false {
                        metric("Steep Descent Time", clock(rehab.steepDescentSeconds))
                    }
                }
            }
            Section("True Effort Score") {
                if let result = summary.result {
                    metric("Score", result.adjusted.formatted(.number.precision(.fractionLength(0))))
                    metric("Range", ScoreRange(score: result.adjusted).rawValue)
                    ForEach(EffortClass.allCases, id: \.self) { band in
                        let time = result.time(in: band)
                        if time >= 1 { metric(band.label, clock(time)) }
                    }
                    if summary.hardDownhillSeconds >= 60 {
                        metric("Hard Effort Downhill", clock(summary.hardDownhillSeconds))
                    }
                    metric("Average Heart Rate", bpm(result.averageHeartRate))
                    if let expected = result.expectedHeartRate {
                        metric("Expected Heart Rate", bpm(expected))
                    }
                    if let gap = result.meanResidual {
                        metric("Heart Rate vs. Expected", (gap >= 0 ? "+" : "") + gap.formatted(.number.precision(.fractionLength(0))) + " bpm")
                    }
                } else {
                    Text(summary.seconds < 60
                         ? "An effort score needs at least one minute of active running data."
                         : "This run had too little complete sensor data for an effort score.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let covered = summary.scoredSeconds, summary.seconds > 0 {
                    let fraction = min(1, covered / summary.seconds)
                    metric("Sensor Coverage", fraction.formatted(.percent.precision(.fractionLength(0))))
                }
                if summary.indoor == true, summary.result != nil {
                    Text("Scored at a fixed 0.5% grade.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let result = summary.result {
                Section("Score Details") {
                    metric("Base Score", result.raw.formatted(.number.precision(.fractionLength(1))))
                    if result.varianceMultiplier > 1 {
                        metric("Effort Changes", multiplier(result.varianceMultiplier))
                    }
                    if result.durationFactor > 1 {
                        metric("Time on Feet", multiplier(result.durationFactor))
                    }
                    if result.transitionLoad > 0 {
                        let points = (0.1 * result.transitionLoad).formatted(.number.precision(.fractionLength(1)))
                        metric("Surges", "+" + points)
                    }
                }
            }
            Section {
                Picker("How did it feel?", selection: feeling(for: summary)) {
                    Text("Skip").tag(Int?.none)
                    ForEach(1...10, id: \.self) { rating in
                        Text(rating, format: .number).tag(Optional(rating))
                    }
                }
            }
            if let replay = run.lastReplay {
                Section("Field Recording") {
                    Text("The CSV includes timestamps, heart rate, pace, cadence, vertical oscillation, grade, altitude, and your optional session RPE. Timestamps and altitude can suggest where you ran. GPS coordinates are excluded.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    let export = RunCSV(summary: summary, replay: replay, rating: feeling(for: summary).wrappedValue)
                    ShareLink(item: export, preview: SharePreview("TES Inputs and Session RPE")) {
                        Label("Share CSV", systemImage: "square.and.arrow.up")
                    }
                }
            }
            if let rehab = summary.rehab {
                Section("Next Run") {
                    if let target = rehab.nextCadenceTarget {
                        Text("Cadence target now \(target.lowerBound)–\(target.upperBound)")
                    }
                    Text("Baseline: \(rehab.baselineRuns) outdoor run" + (rehab.baselineRuns == 1 ? "" : "s"))
                        .foregroundStyle(.secondary)
                }
                .font(.footnote)
            }
            if run.phase == .finished, let message = run.message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Summary")
    }

    private func metric(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func clock(_ value: TimeInterval) -> String {
        let total = max(0, Int(value))
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func feeling(for summary: RunSummary) -> Binding<Int?> {
        Binding {
            guard let saved = try? PropertyListDecoder().decode(RunFeeling.self, from: latestRunFeeling),
                  saved.workoutDate == summary.date else { return nil }
            return saved.rating
        } set: { rating in
            guard let rating else {
                latestRunFeeling = Data()
                return
            }
            let entry = RunFeeling(workoutDate: summary.date, rating: rating)
            if let data = try? PropertyListEncoder().encode(entry) {
                latestRunFeeling = data
            }
        }
    }

    private func elevation(_ meters: Double) -> String {
        let value = meters * (units ? 1 : 3.28084)
        return value.formatted(.number.precision(.fractionLength(0))) + (units ? " m" : " ft")
    }

    private func distance(_ meters: Double) -> String {
        let value = meters / (units ? 1000 : 1609.344)
        return value.formatted(.number.precision(.fractionLength(2))) + (units ? " km" : " mi")
    }

    private func pace(_ minutesPerKilometer: Double?) -> String {
        guard let minutesPerKilometer else { return "—" }
        return clock((minutesPerKilometer * (units ? 60 : 96.56064)).rounded()) + (units ? " /km" : " /mi")
    }

    private func bpm(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0))) + " bpm"
    }

    private func multiplier(_ value: Double) -> String {
        "×" + value.formatted(.number.precision(.fractionLength(2)))
    }

}
