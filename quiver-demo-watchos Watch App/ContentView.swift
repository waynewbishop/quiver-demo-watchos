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
    @AppStorage("intervalWarmupSeconds") private var intervalWarmupSeconds = 0
    @AppStorage("intervalCooldownSeconds") private var intervalCooldownSeconds = 0
    @AppStorage(ActionButtonPress.key) private var actionButtonPress = ActionButtonPress.fallback.rawValue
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
    /// 0 is the controls, one swipe to the left of the run pages (as in Apple's Workout app); 1 is the pages.
    @State private var side = 1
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
            case .starting:
                // Big and glanceable: nothing to read before the run starts.
                VStack(spacing: 10) {
                    ProgressView().controlSize(.large)
                    Text("Starting run").font(.title3.weight(.bold))
                    if run.canCancelStart {
                        Button("Cancel", role: .cancel) { run.cancelStart() }
                            .buttonStyle(.bordered)
                    }
                }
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
            Picker("Distance", selection: $units) {
                Text("Miles").tag(false)
                Text("Kilometers").tag(true)
            }
            NavigationLink("About TES") {
                EffortGuideView(baselineStatus: run.baselineStatus,
                                baselineEquation: run.baselineEquation,
                                showsRehab: true)
            }
            Section {
                Toggle("Intervals", isOn: $intervalsEnabled)
                if intervalsEnabled {
                    Stepper("Warm-up Walk: \(minutes(intervalWarmupSeconds))", value: $intervalWarmupSeconds, in: 0...1800, step: 60)
                    Stepper("Run: \(clock(Double(intervalWorkSeconds)))", value: $intervalWorkSeconds, in: 15...1800, step: 15)
                    Stepper("Walk: \(clock(Double(intervalRecoverySeconds)))", value: $intervalRecoverySeconds, in: 15...900, step: 15)
                    Stepper("Repeats: \(intervalRepetitions)", value: $intervalRepetitions, in: 1...20)
                    Stepper("Cool-down Walk: \(minutes(intervalCooldownSeconds))", value: $intervalCooldownSeconds, in: 0...1800, step: 60)
                }
            } header: {
                Text("Run–Walk")
            } footer: {
                if intervalsEnabled, let plan = intervalPlanSetting {
                    Text("\(clock(plan.runningSeconds)) of running · \(clock(plan.totalSeconds)) in all. The last run has no walk after it.")
                }
            }
            Section {
                Picker("Action Button", selection: $actionButtonPress) {
                    ForEach(ActionButtonPress.allCases, id: \.rawValue) { press in
                        Text(press.title).tag(press.rawValue)
                    }
                }
                .onChange(of: actionButtonPress) {
                    // Switch the Action button mid-run too.
                    if run.phase == .running || run.phase == .paused { run.donateActionButton() }
                }
            } footer: {
                Text("Apple Watch Ultra: what a press does during a run. Choose TES Demo in Settings › Action Button first. Press it with the side button to pause or resume.")
            }
            Picker("Primary Metric", selection: $primaryPace) {
                ForEach(PaceDisplay.allCases, id: \.self) { option in
                    Text(option.title).tag(option)
                }
            }
            // No group heading: the Rehab Mode switch names the group, and the rows below only show when it is on.
            Section {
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

    /// The run–walk session Run Settings describes, warm-up and cool-down included.
    private var intervalPlanSetting: RunIntervals? {
        RunIntervals(repetitions: intervalRepetitions, workSeconds: Double(intervalWorkSeconds),
                     recoverySeconds: Double(intervalRecoverySeconds),
                     warmupSeconds: Double(intervalWarmupSeconds), cooldownSeconds: Double(intervalCooldownSeconds))
    }

    private func minutes(_ seconds: Int) -> String {
        seconds == 0 ? "Off" : clock(Double(seconds))
    }

    private func startButton(indoor: Bool) -> some View {
        Button {
            let plan = intervalsEnabled ? intervalPlanSetting : nil
            page = plan == nil ? 0 : 1
            side = 1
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
        case .warmup:
            metric("Warm-up Walk", clock(interval.remaining.rounded(.up)))
        case .work(let repetition):
            metric("Run \(repetition) of \(intervalRepetitions)", clock(interval.remaining.rounded(.up)))
        case .recovery(let repetition):
            metric("Walk \(repetition) of \(intervalRepetitions)", clock(interval.remaining.rounded(.up)))
        case .cooldown:
            metric("Cool-down Walk", clock(interval.remaining.rounded(.up)))
        case .complete:
            Label("Intervals Complete", systemImage: "checkmark.circle")
        }
    }

    private func averagePace(seconds: TimeInterval, meters: Double) -> Double? {
        guard seconds > 0, meters > 0 else { return nil }
        return seconds / 60 / (meters / 1000)
    }

    /// Pause, Resume and End Run sit one swipe to the side of whichever run page is showing, so the runner
    /// never has to scroll through the pages to reach them.
    private var workout: some View {
        TabView(selection: $side) {
            workoutControls.tag(0)
            runPages.tag(1)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        // A run started from the Action button opens on the run pages too.
        .onAppear { side = 1 }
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

    private var workoutControls: some View {
        VStack(spacing: 8) {
            Button(run.phase == .paused ? "Resume" : "Pause",
                   systemImage: run.phase == .paused ? "play.fill" : "pause.fill") {
                let resuming = run.phase == .paused
                run.pauseOrResume()
                // After Resume, go straight back to the page the runner was on.
                if resuming { withAnimation { side = 1 } }
            }
            .handGestureShortcut(.primaryAction)
            Button("End Run", systemImage: "stop.fill", role: .destructive) { confirmEnd = true }
        }
    }

    private var runPages: some View {
        TabView(selection: $page) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(run.phase == .paused ? "Paused" : primaryPace.title)
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    // The workout is recording; GPS may still be locking after the sensor check closed.
                    if !run.isIndoor, run.grade == nil, run.phase == .running {
                        Text("Finding GPS").font(.caption2).foregroundStyle(.yellow)
                    }
                }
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
                TESGauge(score: run.liveScore)
                    .padding(.top, 2)
                TESInputsRow(cadence: run.cadence, grade: run.grade,
                             verticalOscillation: run.verticalOscillation)
            }
            .monospacedDigit()
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The run's elevation so far, faint along the bottom edge of the screen behind the numbers
            // (outdoor runs only). The page keeps its layout; the profile fills the space under it.
            .background {
                VStack {
                    Spacer(minLength: 0)
                    ElevationProfile(altitudes: run.elevationTrace)
                        .frame(height: 44)
                }
                .ignoresSafeArea(edges: .bottom)
            }
            .tag(0)

            if run.rehabSettings.enabled {
                RehabPageView(run: run, pace: pace, clock: clock, secondsPerPaceUnit: units ? 60 : 96.56064)
                    .tag(5)
            }

            // Effort sits right after the Rehab (cadence) page, ahead of Laps.
            VStack(alignment: .leading, spacing: 6) {
                // Effort and heart rate against expected side by side, to leave room for the chart and inputs.
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Effort").font(.caption).foregroundStyle(.secondary)
                        Text(run.effort?.label ?? "—")
                            .font(.system(size: 26, weight: .semibold, design: .rounded))
                            .foregroundStyle(.tint)
                            .minimumScaleFactor(0.6)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("HR vs. Expected").font(.caption).foregroundStyle(.secondary)
                        let gap = run.liveResidual.map { (($0 >= 0) ? "+" : "") + $0.formatted(.number.precision(.fractionLength(0))) } ?? "—"
                        Text("\(Text(gap).font(.system(size: 26, weight: .semibold, design: .rounded)))\(Text(" bpm").font(.caption).foregroundStyle(.secondary))")
                            .monospacedDigit()
                            .minimumScaleFactor(0.6)
                    }
                    .accessibilityElement(children: .combine)
                }
                if run.heartRateMissing {
                    Text("No heart rate · TES paused").font(.caption2).foregroundStyle(.secondary)
                }
                // How heart rate has tracked the workload across the run, centred between the numbers above
                // and the inputs row below.
                Spacer(minLength: 4)
                if run.residualTrace.count >= 2 {
                    ResidualChart(points: run.residualTrace)
                        .frame(height: 64)
                }
                Spacer(minLength: 4)
                // The same TES inputs row as under the gauge on the Pace page.
                TESInputsRow(cadence: run.cadence, grade: run.grade,
                             verticalOscillation: run.verticalOscillation)
                if run.effort == nil {
                    Text(run.phase == .paused ? "Run paused" : "Waiting for running data")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .tag(2)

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

        }
        .tabViewStyle(.verticalPage)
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

    /// Leads with the reason to open it: the score, its range and the residual chart (and, on a Rehab run,
    /// cap used and cadence adherence first), then How did it feel? while the run is fresh, then the
    /// standard stats and the detail.
    private func summaryScreen(_ summary: RunSummary) -> some View {
        List {
            if let rehab = summary.rehab, let result = summary.result,
               rehab.loadCap != nil || rehab.inTargetFraction != nil {
                Section("Rehab") {
                    if let cap = rehab.loadCap {
                        metric("Cap Used", result.raw.formatted(.number.precision(.fractionLength(0))) + " of \(cap)")
                    }
                    if let share = rehab.inTargetFraction {
                        metric("In Cadence Target", share.formatted(.percent.precision(.fractionLength(0))))
                    }
                }
            }
            Section("True Effort Score") {
                if let result = summary.result {
                    metric("Score", result.adjusted.formatted(.number.precision(.fractionLength(0))))
                    metric("Range", ScoreRange(score: result.adjusted).rawValue)
                    // The whole run's heart rate against expected, as on the Effort page during the run.
                    if let trace = summary.residualTrace, trace.count >= 2 {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Heart Rate vs. Expected").font(.caption).foregroundStyle(.secondary)
                            ResidualChart(points: trace).frame(height: 70)
                        }
                    }
                } else {
                    Text(summary.seconds < 60
                         ? "An effort score needs at least one minute of active running data."
                         : "This run had too little complete sensor data for an effort score.")
                        .font(.footnote).foregroundStyle(.secondary)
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
            Section {
                metric("Distance", distance(summary.meters))
                if let meters = summary.elevationMeters {
                    metric("Elevation Gain", elevation(meters))
                }
                metric("Time", clock(summary.seconds))
                metric("Average Pace", pace(summary.meters > 0 ? summary.seconds / 60 / (summary.meters / 1000) : nil))
            }
            if let inputs = summary.inputs {
                // The averages of what TES scored on: everything that went into the number above.
                Section("What TES Scored") {
                    Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                        GridRow {
                            inputAverage("Heart Rate", "\(Int(inputs.heartRate.rounded()))", "bpm")
                            inputAverage("Pace", pace(inputs.pace), "")
                        }
                        GridRow {
                            inputAverage("Cadence", "\(Int(inputs.cadence.rounded()))", "spm")
                            inputAverage("Grade", inputs.grade.formatted(.number.precision(.fractionLength(1))), "%")
                        }
                        GridRow {
                            inputAverage("VO", inputs.verticalOscillation.formatted(.number.precision(.fractionLength(1))), "cm")
                        }
                    }
                }
            }
            if let rehab = summary.rehab, summary.result != nil {
                Section("Load") {
                    metric("Running Load", rehab.runningLoad.formatted(.number.precision(.fractionLength(1))))
                    metric("Walking Load", rehab.walkingLoad.formatted(.number.precision(.fractionLength(1))))
                    if let cadence = rehab.runningCadence {
                        metric("Running Cadence", "\(Int(cadence.rounded())) spm")
                    }
                    if summary.indoor == false {
                        metric("Steep Descent Time", clock(rehab.steepDescentSeconds))
                    }
                }
            }
            if let result = summary.result {
                Section("Effort") {
                    ForEach(EffortClass.allCases, id: \.self) { band in
                        let time = result.time(in: band)
                        if time >= 1 { metric(band.label, clock(time)) }
                    }
                    if summary.hardDownhillSeconds >= 60 {
                        metric("Hard Effort Downhill", clock(summary.hardDownhillSeconds))
                    }
                    if let expected = result.expectedHeartRate {
                        metric("Expected Heart Rate", bpm(expected))
                    }
                    if let gap = result.meanResidual {
                        metric("Heart Rate vs. Expected", (gap >= 0 ? "+" : "") + gap.formatted(.number.precision(.fractionLength(0))) + " bpm")
                    }
                    if let covered = summary.scoredSeconds, summary.seconds > 0 {
                        let fraction = min(1, covered / summary.seconds)
                        metric("Sensor Coverage", fraction.formatted(.percent.precision(.fractionLength(0))))
                    }
                    if summary.indoor == true {
                        Text("Scored at a fixed 0.5% grade.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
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

    private func inputAverage(_ name: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.caption2).foregroundStyle(.secondary)
            Text("\(Text(value).font(.headline))\(Text(unit.isEmpty ? "" : " " + unit).font(.caption2).foregroundStyle(.secondary))")
                .monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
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
