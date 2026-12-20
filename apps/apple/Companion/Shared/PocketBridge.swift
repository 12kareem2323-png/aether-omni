import Foundation
import Observation
import WatchConnectivity

/// Persist before transport. Interactive messages lower latency when both apps
/// are awake. The latest context and a durable queue cover interruptions.
@MainActor @Observable
final class PocketBridge: NSObject, WCSessionDelegate {
    static let shared = PocketBridge()
    private(set) var state = PocketState()
    private(set) var paired = false
    private(set) var reachable = false
    private(set) var phoneNeedsUnlock = false
    private(set) var changes = 0
    var warning: String?
    @ObservationIgnored private var link: WCSession?
    @ObservationIgnored private var activating = false
    @ObservationIgnored private var lastSent: Data?
    private static let key = "aether.capture.v1"

    #if AETHER_PAIR_TEST && DEBUG && targetEnvironment(simulator)
    @ObservationIgnored private var startedTrial = false

    // Only compiled into the separate simulator pair-check bundles.
    private func seedTrial() async throws {
        guard !startedTrial, Bundle.main.bundleIdentifier?.contains(".paircheck") == true else { return }
        startedTrial = true
        let store = PocketStore.live
        let saved = try await store.state()
        #if os(iOS)
        if saved.reviews.isEmpty && saved.receipts.isEmpty {
            try await store.request(Capture("Review beam reactions", kind: .task))
        }
        #else
        if saved.recent.isEmpty {
            try await store.enqueue(Capture("From the wrist"))
        }
        #endif
    }

    #if AETHER_TEST_RELAY
    // Opt-in test transport ONLY. No sockets, production state, or host paths.
    // The test runner copies the same opaque payload as WatchConnectivity
    // between two isolated simulator sandboxes. It cannot fabricate a receipt.
    @ObservationIgnored private var relay: Task<Void, Never>?
    private func startRelay() {
        guard relay == nil, Bundle.main.bundleIdentifier?.contains(".paircheck") == true else { return }
        relay = Task { [weak self] in
            let directory = URL.applicationSupportDirectory.appending(path: "Trial")
            let incoming = directory.appending(path: "in")
            let outgoing = directory.appending(path: "out")
            var previousIn: Data?
            var previousOut: Data?
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                while !Task.isCancelled, let self {
                    if let packet = try? Data(contentsOf: incoming), previousIn != packet {
                        await self.accept(packet)
                        previousIn = packet
                    }
                    let packet = try await PocketStore.live.packet()
                    if packet != previousOut {
                        try packet.write(to: outgoing, options: .atomic)
                        previousOut = packet
                    }
                    try await Task.sleep(for: .milliseconds(300))
                }
            } catch is CancellationError {
                return
            } catch {
                self?.warning = error.localizedDescription
            }
        }
    }
    #endif
    #endif

    func start() async {
        #if AETHER_PAIR_TEST && DEBUG && targetEnvironment(simulator)
        do { try await seedTrial() } catch { warning = error.localizedDescription; return }
        #endif
        await load()
        #if AETHER_PAIR_TEST && AETHER_TEST_RELAY && DEBUG && targetEnvironment(simulator)
        startRelay()
        return
        #else
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-AetherUIFixture") { return }
        #endif
        guard WCSession.isSupported() else { return }
        if link == nil {
            let session = WCSession.default
            session.delegate = self
            link = session
        }
        if link?.activationState == .activated {
            await sync(force: true)
        } else if link?.activationState == .notActivated, !activating {
            // Re-entering the app, or pressing Sync now, retries an activation
            // that failed while the companion was installing.
            activating = true
            link?.activate()
        }
        #endif
    }

    func load() async {
        do {
            let saved = try await PocketStore.live.state()
            if saved.instance != state.instance || saved.revision >= state.revision { state = saved }
        } catch { warning = error.localizedDescription }
    }

    func commit(_ capture: Capture, review: Bool = false) async throws {
        if review { try await PocketStore.live.request(capture) }
        else { try await PocketStore.live.enqueue(capture) }
        changes += 1
        await start()
    }

    func decide(_ draft: Capture, approve: Bool) async {
        do {
            try await PocketStore.live.decide(draft, approve: approve)
            changes += 1
            await load()
            await sync(force: true)
        } catch { warning = error.localizedDescription }
    }

    func sync(force: Bool = false) async {
        guard let session = link, session.activationState == .activated else { return }
        #if os(iOS)
        paired = session.isPaired && session.isWatchAppInstalled
        #else
        phoneNeedsUnlock = session.iOSDeviceNeedsUnlockAfterRebootForReachability
        paired = session.isCompanionAppInstalled
        #endif
        // During activation, reachability can update before the installed flag.
        // A receipt still requires a durable write on the receiving device.
        reachable = session.isReachable
        paired = paired || reachable
        guard paired else { return }
        #if AETHER_PAIR_TEST && targetEnvironment(simulator)
        print("Pair check. Installed or reachable \(paired), interactive \(reachable), force \(force)")
        #endif
        do {
            let bytes = try await PocketStore.live.packet()
            guard session === link, session.activationState == .activated, force || lastSent != bytes else { return }
            let payload: [String: Any] = [Self.key: bytes]
            // The receiver confirms changes after its own durable write.
            // Never consider a message callback proof that a note has been saved.
            if session.isReachable {
                // WCSession invokes failure callbacks on its operation queue.
                // Do not pass an implicitly main-actor-isolated closure here.
                // Context transfer and persisted receipts handle a missed send.
                session.sendMessageData(bytes, replyHandler: nil, errorHandler: nil)
            }
            #if !targetEnvironment(simulator) && os(watchOS)
            if state.pendingCount > 0, session.outstandingUserInfoTransfers.count < 4,
               !session.outstandingUserInfoTransfers.contains(where: { $0.userInfo[Self.key] as? Data == bytes }) {
                session.transferUserInfo(payload)
            }
            #endif
            try session.updateApplicationContext(payload)
            lastSent = bytes
            #if AETHER_PAIR_TEST && targetEnvironment(simulator)
            print("Handed packet to WCSession. Size \(bytes.count)")
            #endif
        } catch {
            #if AETHER_PAIR_TEST && targetEnvironment(simulator)
            print("WCSession error \((error as NSError).code)")
            #endif
            // A disconnected phone is normal. Preserve the local queue and
            // signal the pending state without interrupting a dictation sheet.
            reachable = false
            lastSent = nil
        }
    }

    private func accept(_ data: Data) async {
        do {
            let before = state.revision
            let reply = try await PocketStore.live.receive(data)
            await load()
            if before != state.revision { changes += 1 }
            if reply { await sync(force: true) }
        } catch { warning = error.localizedDescription }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let active = activationState == .activated
        let cached = active ? session.receivedApplicationContext["aether.capture.v1"] as? Data : nil
        Task { @MainActor in
            self.activating = false
            guard active else {
                self.reachable = false
                self.paired = false
                self.lastSent = nil
                return
            }
            if let cached { await self.accept(cached) }
            await self.sync(force: true)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in await self.sync(force: true) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        if let value = applicationContext["aether.capture.v1"] as? Data {
            Task { @MainActor in await self.accept(value) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        if let value = userInfo["aether.capture.v1"] as? Data {
            Task { @MainActor in await self.accept(value) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        Task { @MainActor in await self.accept(messageData) }
    }

    #if os(iOS)
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in await self.sync(force: true) }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in self.paired = false; self.reachable = false }
    }
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        Task { @MainActor in
            self.lastSent = nil
            self.activating = true
            self.link?.activate()
        }
    }
    #elseif os(watchOS)
    nonisolated func sessionCompanionAppInstalledDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.lastSent = nil
            await self.start()
        }
    }
    #endif
}
