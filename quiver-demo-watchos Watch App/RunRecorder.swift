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
import CoreLocation
import CoreMotion
import HealthKit
import Observation
import Quiver
import WatchKit
import WidgetKit

@MainActor @Observable
final class RunRecorder: NSObject {
    enum Phase { case ready, starting, running, paused, saving, saveFailed, finished }

    var phase = Phase.ready
    var seconds: TimeInterval = 0
    private(set) var interval: RunIntervals.Position?
    @ObservationIgnored private(set) var intervalPlan: RunIntervals?
    var meters = 0.0
    var pace: Double?
    var heartRate: Double?
    var cadence: Double?
    var grade: Double?
    private(set) var verticalOscillation: Double?
    private(set) var elevation = ElevationGain()
    var effort: EffortClass?
    private(set) var liveScore: Double?
    private(set) var liveResidual: Double?

    /// One point of heart rate against what the workload should produce, for the Effort page chart.
    nonisolated struct ResidualPoint: Identifiable, Codable, Equatable, Sendable {
        let id: Int
        let minutes: Double
        let gap: Double
    }

    /// Residual every 10 s across the run. Above zero: heart rate higher than expected. Below: lower.
    private(set) var residualTrace: [ResidualPoint] = []
    @ObservationIgnored private var residualCount = 0

    /// GPS altitude every 10 s across an outdoor run, in metres, for the faint profile on the Pace page.
    private(set) var elevationTrace: [Double] = []
    @ObservationIgnored private var elevationSampledAt: Date?
    @ObservationIgnored private var scoreUpdatedAt: Date?
    @ObservationIgnored private var motionPaused = false
    var splitStart = 0.0
    var splitNumber = 1
    var lastSplit: TimeInterval?
    var splitStartMeters = 0.0
    var lastSplitPace: Double?
    private(set) var summary: RunSummary?
    var message: String?

    /// The Rehab options this run started with; Rehab Mode off for runs started without it.
    private(set) var rehabSettings = RehabSettings.off
    /// What the Rehab page shows: cadence against its target, pace creep and load against the cap.
    private(set) var rehabStatus = RehabMonitor.Status()
    /// The load cap alert to show, if any. The view clears it when the runner dismisses it.
    var capAlert: RehabMonitor.CapLevel?
    /// True while the moving signals are live but the heart-rate reading isn't, so TES waits for it.
    private(set) var heartRateMissing = false
    @ObservationIgnored private var rehabMonitor = RehabMonitor(settings: .off)

    var baselineStatus: String {
        scorer.baseline == nil ? "Learning your usual heart rate" : "Personal baseline available"
    }

    /// The learned expected-heart-rate equation, once a baseline exists.
    var baselineEquation: String? {
        scorer.baseline?.equation()
    }

    /// Runs the heart-rate baseline is currently learning from.
    var baselineRuns: Int { scorer.sessionCount }

    var isIndoor: Bool { indoor }

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private let motion = CMPedometer()
    @ObservationIgnored private let location = CLLocationManager()
    /// The app's one recorder: the screens and the Action button intents both drive it.
    static let shared = RunRecorder()

    @ObservationIgnored private var session: HKWorkoutSession?
    // Wall-clock starts of the current lap and run–walk block, so each can be saved with the workout as
    // a HealthKit lap (and the blocks also as segments). Strava and Fitness read these from Apple Health.
    @ObservationIgnored private var lapStartDate: Date?
    @ObservationIgnored private var blockStartDate: Date?
    @ObservationIgnored private var blockPhase: RunIntervals.Phase?
    /// True while a new run is starting, so the Starting screen can offer Cancel. A recovered workout
    /// never sets it: cancelling there would throw away a run already in progress.
    private(set) var canCancelStart = false
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var route: HKWorkoutRouteBuilder?
    @ObservationIgnored private var routePoints: [CLLocation] = []
    @ObservationIgnored private var recentLocations: [CLLocation] = []
    @ObservationIgnored private var channels: [HKQuantityTypeIdentifier: (Double, Date)] = [:]
    @ObservationIgnored private var stepRate: (Double, Date)?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var scorer = TrueEffortScore()
    @ObservationIgnored private var indoor = false
    @ObservationIgnored private var shownEffortSince: Date?
    @ObservationIgnored private var candidate: EffortClass?
    @ObservationIgnored private var endDate: Date?
    @ObservationIgnored private var collectionEnded = false
    @ObservationIgnored private var replay: RunReplay?
    private(set) var lastReplay: RunReplay?
    @ObservationIgnored private var workoutIdentifier = UUID()
    @ObservationIgnored private var identifierAdded = false
    @ObservationIgnored private var effortSamples: [RunEffortRecord.Sample] = []
    @ObservationIgnored private var timeline: [RunSummary.EffortSample] = []
    @ObservationIgnored private var frameClock = EffortFrame.Clock()

    private static let bpm = HKUnit.count().unitDivided(by: .minute())
    private static let speed = HKUnit.meter().unitDivided(by: .second())
    private static let storage = URL.applicationSupportDirectory.appending(path: "TESDemo")
    private static let legacyStorage = URL.applicationSupportDirectory.appending(path: "Coquille")
    private static let snapshot = storage.appending(path: "runner.plist")
    private static let checkpoint = storage.appending(path: "active-run.plist")
    @ObservationIgnored private var lastCheckpoint: Date?

    /// Checkpoints written before the version was stored came from the 1.6.0 build.
    static let legacyCheckpointVersion = "1.6.0"

    struct Checkpoint: Codable {
        let start: Date
        let identifier: UUID
        let intervals: RunIntervals?
        let frames: [RunReplay.Frame]
        let efforts: [RunEffortRecord.Sample]
        let timeline: [RunSummary.EffortSample]
        let routeArchive: Data?
        let elevation: ElevationGain?
        let lap: LapCheckpoint?
        /// The model and Quiver version the run began with, so recovery replays it unchanged.
        let startingModel: TrueEffortScore?
        let version: String?
        /// The Rehab options the run began with. nil in checkpoints written before Rehab Mode.
        var rehab: RehabSettings? = nil
    }

    struct LapCheckpoint: Codable {
        let start: TimeInterval
        let number: Int
        let lastTime: TimeInterval?
        let startMeters: Double
        let lastPace: Double?
    }

    /// The watch baseline, last summary, and last replay saved after each run.
    struct Snapshot: Codable {
        let scorer: TrueEffortScore
        let summary: RunSummary
        let replay: RunReplay?
    }

    override init() {
        super.init()
        location.delegate = self
        location.activityType = .fitness
        location.desiredAccuracy = kCLLocationAccuracyBest
        if let data = Self.savedData(at: Self.snapshot),
           let saved = try? PropertyListDecoder().decode(Snapshot.self, from: data) {
            scorer = saved.scorer
            summary = saved.summary
            lastReplay = saved.replay
        }
    }

    private static func savedData(at file: URL) -> Data? {
        (try? Data(contentsOf: file))
            ?? (try? Data(contentsOf: legacyStorage.appending(path: file.lastPathComponent)))
    }

    // MARK: - Workout controls

    private static func readTypes() -> Set<HKObjectType> {
        let identifiers: [HKQuantityTypeIdentifier] = [
            .heartRate, .runningSpeed, .distanceWalkingRunning, .runningVerticalOscillation
        ]
        var read: Set<HKObjectType> = [HKObjectType.workoutType()]
        for identifier in identifiers {
            if let type = HKQuantityType.quantityType(forIdentifier: identifier) {
                read.insert(type)
            }
        }
        return read
    }

    private static func shareTypes(indoor: Bool) -> Set<HKSampleType> {
        var share: Set<HKSampleType> = [HKObjectType.workoutType()]
        if !indoor { share.insert(HKSeriesType.workoutRoute()) }
        return share
    }

    /// Asks for Health, Location and Motion access before the first run, so the system prompts appear
    /// during setup rather than at the first Start. Returns whether workouts can be saved.
    @discardableResult
    func requestAccess() async -> Bool {
        do {
            try await store.requestAuthorization(toShare: Self.shareTypes(indoor: false), read: Self.readTypes())
        } catch {
            return false
        }
        location.requestWhenInUseAuthorization()
        if CMPedometer.isCadenceAvailable() {
            let now = Date()
            motion.queryPedometerData(from: now.addingTimeInterval(-60), to: now) { @Sendable _, _ in }
        }
        return store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
    }

    func start(indoor: Bool, intervals: RunIntervals? = nil, rehab: RehabSettings = .off) async {
        guard phase == .ready || phase == .finished else { return }
        phase = .starting
        canCancelStart = true
        defer { canCancelStart = false }
        message = nil
        do {
            let workoutType = HKObjectType.workoutType()
            let routeType = HKSeriesType.workoutRoute()
            try await store.requestAuthorization(toShare: Self.shareTypes(indoor: indoor), read: Self.readTypes())
            guard store.authorizationStatus(for: workoutType) == .sharingAuthorized else {
                message = "Allow TES Demo to save workouts in Health settings."
                phase = .ready
                return
            }
            let config = HKWorkoutConfiguration()
            config.activityType = .running
            config.locationType = indoor ? .indoor : .outdoor
            let session = try HKWorkoutSession(healthStore: store, configuration: config)
            let builder = session.associatedWorkoutBuilder()
            let dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            for identifier: HKQuantityTypeIdentifier in [.runningSpeed, .runningVerticalOscillation] {
                if let type = HKQuantityType.quantityType(forIdentifier: identifier),
                   !dataSource.typesToCollect.contains(type) {
                    dataSource.enableCollection(for: type, predicate: nil)
                }
            }
            builder.dataSource = dataSource
            session.delegate = self
            self.session = session
            self.builder = builder
            self.indoor = indoor
            endDate = nil
            collectionEnded = false
            seconds = 0
            liveScore = nil
            scoreUpdatedAt = nil
            motionPaused = false
            intervalPlan = intervals
            interval = intervals?.position(at: 0)
            rehabSettings = rehab
            rehabMonitor = RehabMonitor(settings: rehab)
            rehabStatus = RehabMonitor.Status()
            capAlert = nil
            meters = 0
            elevation = ElevationGain()
            splitStart = 0
            splitNumber = 1
            lastSplit = nil
            splitStartMeters = 0
            lastSplitPace = nil
            routePoints.removeAll()
            recentLocations.removeAll()
            route = !indoor && store.authorizationStatus(for: routeType) == .sharingAuthorized
                ? HKWorkoutRouteBuilder(healthStore: store, device: .local()) : nil
            scorer.discardRun()
            scorer.location = indoor ? .indoor : .outdoor
            replay = RunReplay(version: TESScoring.version, startingModel: scorer, indoor: indoor)
            timeline.removeAll()
            residualTrace.removeAll()
            residualCount = 0
            elevationTrace.removeAll()
            elevationSampledAt = nil
            effortSamples.removeAll()
            workoutIdentifier = UUID()
            identifierAdded = false
            clearReadings()
            let start = Date()
            lapStartDate = start
            blockStartDate = start
            blockPhase = intervals?.position(at: 0).phase
            session.startActivity(with: start)
            try await builder.beginCollection(at: start)
            guard self.session === session, phase == .starting else { return }
            phase = .running
            canCancelStart = false
            donateActionButton()
            lastCheckpoint = nil
            checkpoint(at: start)
            startSampling(session: session, from: start)
            WKHapticType.start.playOnWatch()
        } catch {
            session?.end()
            builder?.discardWorkout()
            resetSession()
            // A cancelled start already went back to the Start list; it isn't an error.
            if phase == .starting { message = "Couldn’t start the run. " + error.localizedDescription }
            phase = .ready
        }
    }

    /// Past `limit` points, keeps every other one (the first included), so a chart of a long run still
    /// spans start to finish in a bounded number of points. At or under the limit, nothing changes.
    nonisolated static func thinned<Element>(_ values: [Element], limit: Int) -> [Element] {
        guard values.count > limit else { return values }
        return values.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
    }

    /// Keeps the chart under 240 points: past that, every other point is dropped, so a long run still
    /// shows from start to finish.
    private func recordResidual(_ gap: Double) {
        residualCount += 1
        residualTrace.append(ResidualPoint(id: residualCount, minutes: seconds / 60, gap: gap))
        residualTrace = Self.thinned(residualTrace, limit: 240)
    }

    /// The HealthKit events for the run–walk block that just ended: a lap, so Strava shows each run and
    /// walk as its own lap, and a segment, which the Fitness app lists by name.
    private func blockEvents(until end: Date) -> [HKWorkoutEvent] {
        guard let start = blockStartDate, let phase = blockPhase, end > start else { return [] }
        let name: String
        switch phase {
        case .warmup: name = "Warm-up Walk"
        case .work(let n): name = "Run \(n)"
        case .recovery(let n): name = "Walk \(n)"
        case .cooldown: name = "Cool-down Walk"
        case .complete: return []
        }
        let span = DateInterval(start: start, end: end)
        let metadata: [String: Any] = ["TESDemoBlock": name]
        return [HKWorkoutEvent(type: .lap, dateInterval: span, metadata: metadata),
                HKWorkoutEvent(type: .segment, dateInterval: span, metadata: metadata)]
    }

    private func closeBlock(at end: Date) {
        saveEvents(blockEvents(until: end))
        blockStartDate = nil
        blockPhase = nil
    }

    /// Saves the last open block or lap before the workout is finished, and waits for it, so the final
    /// one is part of the saved workout.
    private func closeLaps(at end: Date, builder: HKLiveWorkoutBuilder) async {
        var events = blockEvents(until: end)
        // Without intervals, the final lap is saved only if laps were marked; one lap would add nothing.
        if intervalPlan == nil, splitNumber > 1, let lapStartDate, end > lapStartDate {
            events.append(HKWorkoutEvent(type: .lap, dateInterval: DateInterval(start: lapStartDate, end: end),
                                         metadata: nil))
        }
        blockStartDate = nil
        blockPhase = nil
        lapStartDate = nil
        guard !events.isEmpty else { return }
        try? await builder.addWorkoutEvents(events)
    }

    private func saveEvents(_ events: [HKWorkoutEvent]) {
        guard !events.isEmpty, let builder else { return }
        Task { try? await builder.addWorkoutEvents(events) }
    }

    /// Sets what an Action button press does for the rest of this run, from Run Settings.
    /// Apple Watch Ultra keeps only the latest donation, so calling this again switches it.
    func donateActionButton() {
        let press = ActionButtonPress.saved
        Task {
            switch press {
            case .lap:
                try? await StartRunIntent().donate(result: .result(actionButtonIntent: MarkLapIntent()))
            case .pause:
                try? await StartRunIntent().donate(result: .result(actionButtonIntent: PauseOrResumeRunIntent()))
            }
        }
    }

    /// Backs out of a run that is still starting: ends the session and keeps nothing.
    func cancelStart() {
        guard phase == .starting, canCancelStart else { return }
        canCancelStart = false
        session?.end()
        builder?.discardWorkout()
        resetSession()
        phase = .ready
    }

    /// Reattaches to a running workout and replays the last saved TES frames.
    func recoverWorkout() async {
        guard phase == .ready else { return }
        phase = .starting
        do {
            guard let recovered = try await store.recoverActiveWorkoutSession(),
                  let start = recovered.startDate,
                  recovered.workoutConfiguration.activityType == .running,
                  recovered.state == .running || recovered.state == .paused else {
                phase = .ready
                return
            }
            session = recovered
            recovered.delegate = self
            let builder = recovered.associatedWorkoutBuilder()
            self.builder = builder
            indoor = recovered.workoutConfiguration.locationType == .indoor
            route = !indoor && store.authorizationStatus(for: HKSeriesType.workoutRoute()) == .sharingAuthorized
                ? HKWorkoutRouteBuilder(healthStore: store, device: .local()) : nil
            scorer.discardRun()
            var startingModel = scorer
            var version = TESScoring.version
            var frames: [RunReplay.Frame] = []
            rehabSettings = .off
            if let data = Self.savedData(at: Self.checkpoint),
               let saved = try? PropertyListDecoder().decode(Checkpoint.self, from: data),
               abs(saved.start.timeIntervalSince(start)) < 2 {
                workoutIdentifier = saved.identifier
                intervalPlan = saved.intervals
                timeline = saved.timeline
                effortSamples = saved.efforts
                if let archive = saved.routeArchive,
                   let points = try? NSKeyedUnarchiver.unarchivedArrayOfObjects(ofClass: CLLocation.self, from: archive) {
                    routePoints = points
                }
                if let savedElevation = saved.elevation {
                    elevation = savedElevation
                    elevation.beginSegment()
                }
                if let lap = saved.lap {
                    splitStart = lap.start
                    splitNumber = lap.number
                    lastSplit = lap.lastTime
                    splitStartMeters = lap.startMeters
                    lastSplitPace = lap.lastPace
                }
                if let savedModel = saved.startingModel { startingModel = savedModel }
                version = saved.version ?? Self.legacyCheckpointVersion
                frames = saved.frames
                rehabSettings = saved.rehab ?? .off
            }
            rehabMonitor = RehabMonitor(settings: rehabSettings)
            rehabStatus = RehabMonitor.Status()
            capAlert = nil
            startingModel.location = indoor ? .indoor : .outdoor
            scorer = startingModel
            replay = RunReplay(version: version, startingModel: startingModel, indoor: indoor)
            for frame in frames { replay?.append(frame, to: &scorer) }
            seconds = builder.elapsedTime
            interval = intervalPlan?.position(at: seconds)
            phase = recovered.state == .paused ? .paused : .running
            donateActionButton()
            // A forced break prevents relaunch delay from entering the next TES frame.
            clearReadings()
            startSampling(session: recovered, from: .now)
        } catch {
            message = "Couldn’t recover the active run."
            phase = .ready
        }
    }

    private func startSampling(session: HKWorkoutSession, from start: Date) {
        if !indoor {
            location.requestWhenInUseAuthorization()
            location.startUpdatingLocation()
        }
        if CMPedometer.isCadenceAvailable() {
            motion.startUpdates(from: start) { [weak self] data, _ in
                guard let data, let rate = data.currentCadence?.doubleValue else { return }
                let date = data.endDate
                Task { @MainActor [weak self] in
                    guard let self, self.session === session, self.phase == .running else { return }
                    self.stepRate = (rate * 60, date)
                }
            }
        }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh(at: Date())
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }

    private func checkpoint(at date: Date, force: Bool = false) {
        guard let start = session?.startDate, let replay,
              force || (lastCheckpoint.map { date.timeIntervalSince($0) >= 20 } ?? true) else { return }
        let routeArchive = routePoints.isEmpty ? nil
            : try? NSKeyedArchiver.archivedData(withRootObject: routePoints, requiringSecureCoding: true)
        let lap = LapCheckpoint(start: splitStart, number: splitNumber, lastTime: lastSplit,
                                startMeters: splitStartMeters, lastPace: lastSplitPace)
        let saved = Checkpoint(start: start, identifier: workoutIdentifier, intervals: intervalPlan,
                               frames: replay.frames, efforts: effortSamples, timeline: timeline,
                               routeArchive: routeArchive, elevation: elevation, lap: lap,
                               startingModel: replay.startingModel, version: replay.version,
                               rehab: rehabSettings)
        do {
            try FileManager.default.createDirectory(at: Self.storage, withIntermediateDirectories: true)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try encoder.encode(saved).write(to: Self.checkpoint, options: .atomic)
            lastCheckpoint = date
        } catch {
            return
        }
    }

    func pauseOrResume() {
        motionPaused = false
        if phase == .running { session?.pause() }
        else if phase == .paused { session?.resume() }
    }

    func lap() {
        guard phase == .running else { return }
        let lapTime = max(0, seconds - splitStart)
        let lapDistance = meters - splitStartMeters
        lastSplit = lapTime
        lastSplitPace = lapDistance > 0 ? lapTime / 60 / (lapDistance / 1000) : nil
        splitStart = seconds
        splitStartMeters = meters
        splitNumber += 1
        // With run–walk intervals on, the blocks are the laps; Mark Lap only splits the on-screen lap.
        let now = Date()
        if intervalPlan == nil, let lapStartDate {
            saveEvents([HKWorkoutEvent(type: .lap, dateInterval: DateInterval(start: lapStartDate, end: now),
                                       metadata: nil)])
        }
        lapStartDate = now
        checkpoint(at: .now, force: true)
        WKHapticType.click.playOnWatch()
    }

    func finish() {
        guard phase == .running || phase == .paused else { return }
        session?.stopActivity(with: Date())
    }

    func retrySave() {
        guard phase == .saveFailed, let endDate else { return }
        Task { await save(at: endDate) }
    }

    /// Cancel from the sensor check: throws away a run that has only just started, saving nothing to
    /// Health and leaving the baseline as it was before the run.
    func discardJustStarted() {
        guard phase == .running || phase == .paused else { return }
        builder?.discardWorkout()
        session?.end()
        scorer.discardRun()
        resetSession()
        message = nil
        phase = .ready
    }

    func discardAfterSaveFailure() {
        guard phase == .saveFailed else { return }
        builder?.discardWorkout()
        session?.end()
        scorer.discardRun()
        resetSession()
        message = nil
        phase = .ready
    }

    // MARK: - Sensor capture

    private func clearReadings() {
        channels.removeAll()
        stepRate = nil
        pace = nil
        heartRate = nil
        cadence = nil
        grade = nil
        verticalOscillation = nil
        heartRateMissing = false
        effort = nil
        liveResidual = nil
        frameClock.breakSegment()
        shownEffortSince = nil
        candidate = nil
        rehabMonitor.breakContinuity()
    }

    private func refresh(at now: Date) {
        guard let builder, phase == .running else { return }
        defer { checkpoint(at: now) }
        seconds = builder.elapsedTime
        if let intervalPlan {
            let next = intervalPlan.position(at: seconds)
            if next.phase != interval?.phase {
                closeBlock(at: now)
                blockStartDate = now
                blockPhase = next.phase
                switch next.phase {
                case .warmup: break
                case .work: WKHapticType.start.playOnWatch()
                case .recovery, .cooldown: WKHapticType.directionDown.playOnWatch()
                case .complete: WKHapticType.success.playOnWatch()
                }
            }
            interval = next
            // A recovered workout starts tracking blocks from here; the block before the restart is lost.
            if blockStartDate == nil {
                blockStartDate = now
                blockPhase = next.phase
            }
        }
        if let type = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning) {
            meters = builder.statistics(for: type)?.sumQuantity()?.doubleValue(for: .meter()) ?? meters
        }

        sample(.heartRate, unit: Self.bpm, from: builder)
        sample(.runningSpeed, unit: Self.speed, from: builder)
        sample(.runningVerticalOscillation, unit: .meterUnit(with: .centi), from: builder)

        heartRate = fresh(channels[.heartRate], at: now, maxAge: 12)
        let speed = fresh(channels[.runningSpeed], at: now, maxAge: 6)
        pace = speed.flatMap { $0 > 0.4 ? 1000 / (60 * $0) : nil }
        cadence = fresh(stepRate, at: now, maxAge: 8)
        let terrain = indoor ? (grade: TrueEffortScore.indoorGrade, altitude: 0.0) : terrain(at: now)
        grade = terrain?.grade
        if !indoor, let altitude = terrain?.altitude,
           elevationSampledAt.map({ now.timeIntervalSince($0) >= 10 }) ?? true {
            elevationSampledAt = now
            elevationTrace.append(altitude)
            // Past 360 points, keep every other one, so a long run still shows from start to finish.
            elevationTrace = Self.thinned(elevationTrace, limit: 360)
        }
        verticalOscillation = fresh(channels[.runningVerticalOscillation], at: now, maxAge: 8)
        updateRehab(at: now)

        guard let pace, let cadence, let terrain, let oscillation = verticalOscillation
        else {
            effort = nil
            liveResidual = nil
            heartRateMissing = false
            candidate = nil
            shownEffortSince = nil
            frameClock.breakSegment()
            return
        }
        // Quiver 1.8.0 fits its baseline on every recorded sample, so a stand-in heart rate would train
        // it on a value never measured. TES waits for a fresh reading; HealthKit keeps recording the run.
        guard let heartRate else {
            effort = nil
            liveResidual = nil
            heartRateMissing = true
            candidate = nil
            shownEffortSince = nil
            frameClock.breakSegment()
            return
        }
        heartRateMissing = false

        // Scheduling gaps start a new segment, so TES never charges stale data.
        let frame = RunReplay.Frame(date: now, heartRate: heartRate, pace: pace,
                                    cadence: cadence, grade: terrain.grade, verticalOscillation: oscillation,
                                    altitude: terrain.altitude, heartRateTrust: 1,
                                    beginsSegment: frameClock.beginsSegment(at: now))
        let scored = replay?.append(frame, to: &scorer)
        liveResidual = scorer.currentResidual
        if scoreUpdatedAt.map({ now.timeIntervalSince($0) >= 10 }) ?? true {
            liveScore = scorer.currentScore
            scoreUpdatedAt = now
            if let gap = liveResidual { recordResidual(gap) }
        }
        let reading = scorer.currentEffort
        // Chart durations come from TES's own timer, so coverage matches what it scored.
        if let scored, let reading {
            effortSamples.append(scored)
            timeline.append(RunSummary.EffortSample(activeSeconds: seconds, duration: scored.duration,
                                                    grade: scored.grade, effort: reading,
                                                    walking: RehabMonitor.isWalking(cadence: cadence, pace: pace)))
        }
        if reading != candidate {
            candidate = reading
            shownEffortSince = now
        }
        if let shownEffortSince, now.timeIntervalSince(shownEffortSince) >= 4 {
            effort = candidate
        }
    }

    /// Feeds the Rehab monitor and acts on what it reports: a tap, or the load cap alert.
    private func updateRehab(at now: Date) {
        guard rehabSettings.enabled else { return }
        let events = rehabMonitor.update(at: now, cadence: cadence, pace: pace, score: liveScore)
        if rehabStatus != rehabMonitor.status { rehabStatus = rehabMonitor.status }
        for event in events {
            switch event {
            case .cadenceOutsideTarget:
                WKHapticType.click.playOnWatch()
            case .paceCreeping:
                WKHapticType.directionUp.playOnWatch()
            case .cap(let level):
                capAlert = level
                WKHapticType.notification.playOnWatch()
            }
        }
    }

    private func sample(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from builder: HKLiveWorkoutBuilder) {
        guard let type = HKQuantityType.quantityType(forIdentifier: id),
              let stats = builder.statistics(for: type),
              let quantity = stats.mostRecentQuantity(),
              let time = stats.mostRecentQuantityDateInterval()?.end else { return }
        channels[id] = (quantity.doubleValue(for: unit), time)
    }

    private func fresh(_ sample: (Double, Date)?, at now: Date, maxAge: TimeInterval) -> Double? {
        guard let (value, stamp) = sample, value.isFinite, value > 0,
              abs(now.timeIntervalSince(stamp)) <= maxAge else { return nil }
        return value
    }

    private func terrain(at now: Date) -> (grade: Double, altitude: Double)? {
        RouteGrade.estimate(at: now, along: recentLocations[...])
    }

    /// Updates the complication from the local HealthKit running workout history.
    func refreshWeeklyDistance(including savedWorkout: HKWorkout? = nil) async {
        let now = Date.now
        guard let week = Calendar.autoupdatingCurrent.dateInterval(of: .weekOfYear, for: now) else { return }
        let running = HKQuery.predicateForWorkouts(with: .running)
        let currentWeek = HKQuery.predicateForSamples(withStart: week.start, end: now, options: .strictStartDate)
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [running, currentWeek])
        let query = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [])
        guard var workouts = try? await query.result(for: store) else { return }
        if let savedWorkout, week.contains(savedWorkout.startDate),
           !workouts.contains(where: { $0.uuid == savedWorkout.uuid }) {
            workouts.append(savedWorkout)
        }
        guard !Task.isCancelled,
              Calendar.autoupdatingCurrent.dateInterval(of: .weekOfYear, for: .now) == week else { return }
        let meters = workouts.reduce(0.0) {
            $0 + ($1.totalDistance?.doubleValue(for: .meter()) ?? 0)
        }
        let distance = WeeklyDistance(week: week, meters: meters)
        if let data = try? PropertyListEncoder().encode(distance) {
            UserDefaults(suiteName: RunGlance.suite)?.set(data, forKey: WeeklyDistance.storageKey)
            WidgetCenter.shared.reloadTimelines(ofKind: "WeeklyDistance")
        }
    }

    // MARK: - Saving

    private func save(at end: Date) async {
        guard let builder else { return }
        phase = .saving
        message = nil
        endDate = end
        timer?.cancel()
        location.stopUpdatingLocation()
        motion.stopUpdates()
        seconds = builder.elapsedTime
        let workout: HKWorkout
        do {
            if !collectionEnded {
                if !identifierAdded {
                    // Keep the workout savable even if custom metadata is unavailable.
                    var metadata: [String: Any] = [RunEffortRecord.workoutIdentifierKey: workoutIdentifier.uuidString]
                    if !indoor, let meters = elevation.meters {
                        metadata[HKMetadataKeyElevationAscended] = HKQuantity(unit: .meter(), doubleValue: meters)
                    }
                    try? await builder.addMetadata(metadata)
                    identifierAdded = true
                }
                await closeLaps(at: end, builder: builder)
                try await builder.endCollection(at: end)
                collectionEnded = true
            }
            guard let saved = try await builder.finishWorkout() else {
                phase = .saveFailed
                message = "Health did not return a saved workout."
                return
            }
            workout = saved
        } catch {
            phase = .saveFailed
            message = "Couldn’t save to Health. " + error.localizedDescription
            return
        }
        if let route, !routePoints.isEmpty {
            do {
                try await route.insertRouteData(routePoints)
                _ = try await route.finishRoute(with: workout, metadata: nil)
            } catch {
                message = "Run saved. The route couldn’t be added."
            }
        }
        let duration = workout.duration
        // HealthKit keeps every run; finalize() applies Quiver's 60-second floor to the score.
        let scoredSeconds = scorer.timerTime
        let result = scorer.finalize()
        let rehab = rehabSummary(for: result)
        let summary = RunSummary(date: workout.startDate, seconds: duration,
                                 meters: workout.totalDistance?.doubleValue(for: .meter()) ?? meters,
                                 result: result, scoredSeconds: scoredSeconds, indoor: indoor,
                                 timeline: result == nil ? nil : timeline, elevationMeters: elevation.meters,
                                 rehab: rehab,
                                 inputs: result == nil ? nil : replay.flatMap { RunSummary.InputAverages.from($0.frames) },
                                 residualTrace: result == nil || residualTrace.isEmpty ? nil : residualTrace)
        self.summary = summary
        lastReplay = replay
        if let result,
           workout.metadata?[RunEffortRecord.workoutIdentifierKey] as? String == workoutIdentifier.uuidString {
            do {
                try RunEffortTransfer.shared.enqueue(RunEffortRecord(
                    identifier: workoutIdentifier, version: replay?.version ?? TESScoring.version,
                    score: result.adjusted,
                    samples: effortSamples
                ))
            } catch {
                message = "Run saved. Its effort data couldn’t be queued for iPhone."
            }
        }
        let shared = UserDefaults(suiteName: RunGlance.suite)
        let glance = RunGlance(date: summary.date, meters: summary.meters, score: result?.adjusted)
        if let data = try? PropertyListEncoder().encode(glance) {
            shared?.set(data, forKey: RunGlance.storageKey)
            WidgetCenter.shared.reloadTimelines(ofKind: "LastRun")
        }
        // Kept apart from the last run, so a regular run leaves the Rehab complication's figures alone.
        if rehabSettings.enabled, let result, let rehab {
            let rehabGlance = RehabGlance(date: summary.date, load: result.raw, cap: rehab.loadCap,
                                          cadence: rehab.runningCadence, inTarget: rehab.inTargetFraction)
            if let data = try? PropertyListEncoder().encode(rehabGlance) {
                shared?.set(data, forKey: RehabGlance.storageKey)
                WidgetCenter.shared.reloadTimelines(ofKind: "RehabLoad")
            }
        }
        do {
            try FileManager.default.createDirectory(at: Self.storage, withIntermediateDirectories: true)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let data = try encoder.encode(Snapshot(scorer: scorer, summary: summary,
                                                   replay: replay))
            try data.write(to: Self.snapshot, options: .atomic)
        } catch {
            message = "Run saved to Health. TES Demo couldn’t save its local summary."
        }
        session?.end()
        resetSession()
        phase = .finished
        WKHapticType.stop.playOnWatch()
        await refreshWeeklyDistance(including: workout)
    }

    /// The Rehab view of the run just finished. With Rehab Mode on and an automatic target, it also moves
    /// the cadence target toward this run's running cadence and records the new target for the summary.
    private func rehabSummary(for result: TESResult?) -> RehabSummary? {
        guard let result, let replay else { return nil }
        let settings = rehabSettings
        let stats = RehabSummary.frameStats(replay.frames, target: settings.enabled ? settings.cadenceTarget : nil,
                                            indoor: indoor)
        var nextTarget: ClosedRange<Int>?
        if settings.enabled, let cadence = stats.runningCadence,
           stats.runningSeconds >= RehabSummary.minimumRunningSecondsForTarget,
           !UserDefaults.standard.bool(forKey: RehabSettings.Key.cadenceManual) {
            let current = RehabSettings.load().cadenceTarget
            let target = RehabSettings.nextCadenceTarget(current: current, runningCadence: cadence)
            if target != current {
                RehabSettings.saveAutomaticTarget(target)
                nextTarget = target
            }
        }
        let split = RehabSummary.loadSplit(result, timeline: timeline)
        let inTarget = settings.enabled && settings.cadenceTarget != nil && stats.runningSeconds > 0
            ? stats.inTargetSeconds / stats.runningSeconds : nil
        return RehabSummary(runningLoad: split.running, walkingLoad: split.walking,
                            loadCap: settings.enabled ? settings.loadCap : nil,
                            inTargetFraction: inTarget, runningCadence: stats.runningCadence,
                            steepDescentSeconds: stats.steepDescentSeconds, nextCadenceTarget: nextTarget,
                            baselineRuns: scorer.sessionCount)
    }

    private func resetSession() {
        timer?.cancel()
        timer = nil
        location.stopUpdatingLocation()
        motion.stopUpdates()
        session = nil
        builder = nil
        route = nil
        replay = nil
        routePoints.removeAll()
        recentLocations.removeAll()
        try? FileManager.default.removeItem(at: Self.checkpoint)
        try? FileManager.default.removeItem(at: Self.legacyStorage.appending(path: Self.checkpoint.lastPathComponent))
    }
}

extension RunRecorder: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in
            guard session === workoutSession else { return }
            switch toState {
            case .paused where phase == .running:
                if let builder { seconds = builder.elapsedTime }
                clearReadings()
                recentLocations.removeAll()
                elevation.beginSegment()
                checkpoint(at: date, force: true)
                phase = .paused
            case .running where phase == .paused:
                phase = .running
            case .stopped where phase == .running || phase == .paused:
                await save(at: date)
            default:
                break
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didGenerate event: HKWorkoutEvent) {
        let type = event.type
        Task { @MainActor in
            guard session === workoutSession else { return }
            if type == .motionPaused, phase == .running {
                motionPaused = true
                workoutSession.pause()
            } else if type == .motionResumed, motionPaused {
                motionPaused = false
                workoutSession.resume()
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        Task { @MainActor in
            guard session === workoutSession, phase != .saving, phase != .saveFailed else { return }
            if phase == .running || phase == .paused {
                await save(at: Date())
            } else {
                builder?.discardWorkout()
                resetSession()
                phase = .ready
                message = error.localizedDescription
            }
        }
    }
}

extension RunRecorder: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            guard phase == .running, !indoor else { return }
            for point in locations where point.horizontalAccuracy >= 0 && point.horizontalAccuracy <= 20 {
                if route != nil, routePoints.last.map({ point.timestamp > $0.timestamp }) ?? true {
                    routePoints.append(point)
                }
                guard point.verticalAccuracy >= 0, point.verticalAccuracy <= 15,
                      recentLocations.last.map({ point.timestamp > $0.timestamp }) ?? true else { continue }
                elevation.record(altitude: point.altitude)
                recentLocations.append(point)
                recentLocations.removeAll { point.timestamp.timeIntervalSince($0.timestamp) > 50 }
            }
        }
    }
}

private extension WKHapticType {
    func playOnWatch() { WKInterfaceDevice.current().play(self) }
}
