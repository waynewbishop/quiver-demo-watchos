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
    @ObservationIgnored private var intervalPlan: RunIntervals?
    var meters = 0.0
    var pace: Double?
    var heartRate: Double?
    var cadence: Double?
    var grade: Double?
    private(set) var elevation = ElevationGain()
    var effort: EffortClass?
    private(set) var liveScore: Double?
    private(set) var liveResidual: Double?
    @ObservationIgnored private var scoreUpdatedAt: Date?
    @ObservationIgnored private var motionPaused = false
    var splitStart = 0.0
    var splitNumber = 1
    var lastSplit: TimeInterval?
    var splitStartMeters = 0.0
    var lastSplitPace: Double?
    private(set) var summary: RunSummary?
    var message: String?

    var baselineStatus: String {
        scorer.baseline == nil ? "Learning your usual heart rate" : "Personal baseline available"
    }

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private let motion = CMPedometer()
    @ObservationIgnored private let location = CLLocationManager()
    @ObservationIgnored private var session: HKWorkoutSession?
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
    @ObservationIgnored private var lastFrame: Date?

    private static let bpm = HKUnit.count().unitDivided(by: .minute())
    private static let speed = HKUnit.meter().unitDivided(by: .second())
    private static let storage = URL.applicationSupportDirectory.appending(path: "TESDemo")
    private static let legacyStorage = URL.applicationSupportDirectory.appending(path: "Coquille")
    private static let snapshot = storage.appending(path: "runner.plist")
    private static let checkpoint = storage.appending(path: "active-run.plist")
    @ObservationIgnored private var lastCheckpoint: Date?

    private struct Checkpoint: Codable {
        let start: Date
        let identifier: UUID
        let intervals: RunIntervals?
        let frames: [RunReplay.Frame]
        let efforts: [RunEffortRecord.Sample]
        let timeline: [RunSummary.EffortSample]
        let routeArchive: Data?
        let elevation: ElevationGain?
        let lap: LapCheckpoint?
    }

    private struct LapCheckpoint: Codable {
        let start: TimeInterval
        let number: Int
        let lastTime: TimeInterval?
        let startMeters: Double
        let lastPace: Double?
    }

    private struct Snapshot: Codable {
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

    func start(indoor: Bool, intervals: RunIntervals? = nil) async {
        guard phase == .ready || phase == .finished else { return }
        phase = .starting
        message = nil
        do {
            let workoutType = HKObjectType.workoutType()
            let routeType = HKSeriesType.workoutRoute()
            let identifiers: [HKQuantityTypeIdentifier] = [
                .heartRate, .runningSpeed, .distanceWalkingRunning, .runningVerticalOscillation
            ]
            var read: Set<HKObjectType> = [workoutType]
            for identifier in identifiers {
                if let type = HKQuantityType.quantityType(forIdentifier: identifier) {
                    read.insert(type)
                }
            }
            var share: Set<HKSampleType> = [workoutType]
            if !indoor { share.insert(routeType) }
            try await store.requestAuthorization(toShare: share, read: read)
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
            replay = RunReplay(version: "1.6.0", startingModel: scorer, indoor: indoor)
            timeline.removeAll()
            effortSamples.removeAll()
            workoutIdentifier = UUID()
            identifierAdded = false
            clearReadings()
            let start = Date()
            session.startActivity(with: start)
            try await builder.beginCollection(at: start)
            guard self.session === session, phase == .starting else { return }
            phase = .running
            lastCheckpoint = nil
            checkpoint(at: start)
            startSampling(session: session, from: start)
            WKHapticType.start.playOnWatch()
        } catch {
            session?.end()
            builder?.discardWorkout()
            resetSession()
            message = "Couldn’t start the run. " + error.localizedDescription
            phase = .ready
        }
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
            scorer.location = indoor ? .indoor : .outdoor
            replay = RunReplay(version: "1.6.0", startingModel: scorer, indoor: indoor)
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
                for frame in saved.frames { replay?.append(frame, to: &scorer) }
            }
            seconds = builder.elapsedTime
            interval = intervalPlan?.position(at: seconds)
            phase = recovered.state == .paused ? .paused : .running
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
                               routeArchive: routeArchive, elevation: elevation, lap: lap)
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
        effort = nil
        liveResidual = nil
        lastFrame = nil
        shownEffortSince = nil
        candidate = nil
    }

    private func refresh(at now: Date) {
        guard let builder, phase == .running else { return }
        defer { checkpoint(at: now) }
        seconds = builder.elapsedTime
        if let intervalPlan {
            let next = intervalPlan.position(at: seconds)
            if next.phase != interval?.phase {
                switch next.phase {
                case .work: WKHapticType.start.playOnWatch()
                case .recovery: WKHapticType.directionDown.playOnWatch()
                case .complete: WKHapticType.success.playOnWatch()
                }
            }
            interval = next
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

        guard let heartRate, let pace, let cadence, let terrain,
              let oscillation = fresh(channels[.runningVerticalOscillation], at: now, maxAge: 8)
        else {
            effort = nil
            liveResidual = nil
            candidate = nil
            shownEffortSince = nil
            lastFrame = nil
            return
        }

        // Re-seed the TES clock after scheduling gaps rather than charging stale data.
        let interval = lastFrame.map { now.timeIntervalSince($0) }
        let scoredDuration = interval.flatMap { $0 > 0 && $0 <= 5 ? $0 : nil } ?? 0
        let frame = RunReplay.Frame(date: now, heartRate: heartRate, pace: pace, cadence: cadence,
                                    grade: terrain.grade, verticalOscillation: oscillation,
                                    altitude: terrain.altitude, heartRateTrust: 1,
                                    beginsSegment: scoredDuration == 0)
        replay?.append(frame, to: &scorer)
        lastFrame = now
        liveResidual = scorer.currentResidual
        if scoreUpdatedAt.map({ now.timeIntervalSince($0) >= 10 }) ?? true {
            liveScore = scorer.currentScore
            scoreUpdatedAt = now
        }
        let reading = scorer.currentEffort
        if let reading, scoredDuration > 0 {
            let expectedHeartRate = scorer.currentResidual.map { heartRate - $0 }
            effortSamples.append(RunEffortRecord.Sample(
                date: now, duration: scoredDuration, effort: reading.label, grade: terrain.grade,
                heartRate: heartRate, expectedHeartRate: expectedHeartRate
            ))
            timeline.append(RunSummary.EffortSample(activeSeconds: seconds, duration: scoredDuration,
                                                    grade: terrain.grade, effort: reading))
        }
        if reading != candidate {
            candidate = reading
            shownEffortSince = now
        }
        if let shownEffortSince, now.timeIntervalSince(shownEffortSince) >= 4 {
            effort = candidate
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
        let result: TESResult?
        let scoredSeconds = scorer.timerTime
        if scoredSeconds >= 60 {
            result = scorer.finalize()
        } else {
            scorer.discardRun()
            result = nil
        }
        let summary = RunSummary(date: workout.startDate, seconds: duration,
                                 meters: workout.totalDistance?.doubleValue(for: .meter()) ?? meters,
                                 result: result, scoredSeconds: scoredSeconds, indoor: indoor,
                                 timeline: result == nil ? nil : timeline, elevationMeters: elevation.meters)
        self.summary = summary
        lastReplay = replay
        if let result,
           workout.metadata?[RunEffortRecord.workoutIdentifierKey] as? String == workoutIdentifier.uuidString {
            do {
                try RunEffortTransfer.shared.enqueue(RunEffortRecord(
                    identifier: workoutIdentifier, version: "1.6.0", score: result.adjusted,
                    samples: effortSamples
                ))
            } catch {
                message = "Run saved. Its effort data couldn’t be queued for iPhone."
            }
        }
        let glance = RunGlance(date: summary.date, meters: summary.meters, score: result?.adjusted)
        if let data = try? PropertyListEncoder().encode(glance) {
            UserDefaults(suiteName: RunGlance.suite)?.set(data, forKey: RunGlance.storageKey)
            WidgetCenter.shared.reloadTimelines(ofKind: "LastRun")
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
