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
import Observation
import WatchConnectivity

/// Transfers completed effort records and keeps them available across launches.
@MainActor @Observable
final class RunEffortTransfer: NSObject {
    static let shared = RunEffortTransfer()

    private(set) var revision = 0
    @ObservationIgnored private let session: WCSession?

    private override init() {
        session = WCSession.isSupported() ? .default : nil
        super.init()
        session?.delegate = self
        session?.activate()
    }

    #if os(watchOS)
    /// Writes a completed run to the outbox before asking the system to transfer it.
    func enqueue(_ record: RunEffortRecord) throws {
        let directory = RunEffortRecord.directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: record.identifier.uuidString).appendingPathExtension("plist")
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(record).write(to: file, options: .atomic)
        sendPending()
    }

    /// Retries outbox entries the system no longer has queued.
    func sendPending() {
        guard let session, session.activationState == .activated, session.isCompanionAppInstalled,
              let files = try? FileManager.default.contentsOfDirectory(
                  at: RunEffortRecord.directory, includingPropertiesForKeys: nil
              ) else { return }
        let pending = Set(session.outstandingFileTransfers.map { $0.file.fileURL.lastPathComponent })
        for file in files where file.pathExtension == "plist" && !pending.contains(file.lastPathComponent) {
            session.transferFile(file, metadata: nil)
        }
    }
    #else
    /// Loads the effort record for a matching HealthKit workout identifier.
    func record(for identifier: UUID) -> RunEffortRecord? {
        let file = RunEffortRecord.directory.appending(path: identifier.uuidString).appendingPathExtension("plist")
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? PropertyListDecoder().decode(RunEffortRecord.self, from: data)
    }
    #endif
}

extension RunEffortTransfer: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        #if os(watchOS)
        if activationState == .activated { Task { @MainActor in sendPending() } }
        #endif
    }

    #if os(watchOS)
    nonisolated func sessionCompanionAppInstalledDidChange(_ session: WCSession) {
        Task { @MainActor in sendPending() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in sendPending() }
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer,
                             error: (any Error)?) {
        guard error == nil else { return }
        let name = fileTransfer.file.fileURL.lastPathComponent
        Task { @MainActor in
            let file = RunEffortRecord.directory.appending(path: name)
            try? FileManager.default.removeItem(at: file)
        }
    }
    #else
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // The system removes its temporary file when this callback returns.
        do {
            let data = try Data(contentsOf: file.fileURL)
            let record = try PropertyListDecoder().decode(RunEffortRecord.self, from: data)
            let directory = RunEffortRecord.directory
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let destination = directory.appending(path: record.identifier.uuidString).appendingPathExtension("plist")
            try data.write(to: destination, options: .atomic)
            Task { @MainActor in revision += 1 }
        } catch {
            return
        }
    }
    #endif
}
