import AVFoundation

/// The `AVAudioSession` calls `SharedAudioSession` makes, so tests can fake them.
protocol AudioSessionClient: AnyObject {
    func setCategory(_ category: AVAudioSession.Category, options: AVAudioSession.CategoryOptions) throws
    func setActive(_ active: Bool) throws
}

final class SystemAudioSession: AudioSessionClient {
    private let session = AVAudioSession.sharedInstance()

    func setCategory(_ category: AVAudioSession.Category, options: AVAudioSession.CategoryOptions) throws {
        try session.setCategory(category, mode: .default, options: options)
    }

    func setActive(_ active: Bool) throws {
        try session.setActive(active, options: active ? [] : .notifyOthersOnDeactivation)
    }
}

/// The one owner of the app's audio session (SWF-155). Sounds and the baby monitor each say what they
/// need; the session stays active until neither needs it, so stopping one never silences the other.
final class SharedAudioSession {
    enum User { case sounds, monitor }

    enum Use: Equatable {
        /// Stops other apps' audio.
        case play
        /// Plays along with other apps.
        case playMixed
        /// Makes other apps quieter.
        case playDucking
        case record
    }

    /// Interruptions and route changes, for everyone who uses the session.
    private var handlers: [(NoiseAudioEvent) -> Void] = []
    private let client: any AudioSessionClient
    private var uses: [User: Use] = [:]
    private var applied: Use?
    private var observers: [any NSObjectProtocol] = []

    init(client: any AudioSessionClient = SystemAudioSession()) {
        self.client = client
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        observers = [
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) {
                [weak self] note in
                let event = NoiseAudioEvent.routeChange(
                    reason: note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                MainActor.assumeIsolated { if let event { self?.send(event) } }
            }
        ]
        if #available(iOS 27.0, *) {
            observers += [
                center.addObserver(forName: AVAudioSession.didBecomeInactiveNotification, object: session, queue: .main)
                { [weak self] note in
                    let context =
                        note.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext
                    let event = NoiseAudioEvent.deactivation(context?.source)
                    MainActor.assumeIsolated { if let event { self?.send(event) } }
                },
                center.addObserver(
                    forName: AVAudioSession.resumptionRecommendationNotification, object: session, queue: .main
                ) { [weak self] note in
                    let context =
                        note.userInfo?[AVAudioSession.resumptionContextKey] as? AVAudioSession.ResumptionContext
                    let event = NoiseAudioEvent.resumption(context?.recommendation)
                    MainActor.assumeIsolated { self?.send(event) }
                },
            ]
        } else {
            observers.append(
                center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) {
                    [weak self] note in
                    let event = NoiseAudioEvent.interruption(
                        type: note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                        options: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                    MainActor.assumeIsolated { if let event { self?.send(event) } }
                })
        }
    }

    func observe(_ handler: @escaping (NoiseAudioEvent) -> Void) { handlers.append(handler) }

    private func send(_ event: NoiseAudioEvent) {
        for handler in handlers { handler(event) }
    }

    /// Call before starting an engine. After a failure `user` holds nothing.
    func activate(_ user: User, for use: Use) throws {
        uses[user] = use
        do {
            try apply()
            try client.setActive(true)
        } catch {
            release(user)
            throw error
        }
    }

    /// Call after stopping the engine. Other apps may resume once nobody here uses the session.
    func release(_ user: User) {
        guard uses.removeValue(forKey: user) != nil else { return }
        if uses.isEmpty {
            applied = nil
            try? client.setActive(false)
        } else {
            // Without activating: during a call that is the remaining user's own decision.
            try? apply()
        }
    }

    /// Lets go for a moment. iOS keeps other apps quiet until the session that ducked them deactivates.
    func deactivateBriefly() {
        applied = nil
        try? client.setActive(false)
    }

    var isUsedBySounds: Bool { uses[.sounds] != nil }

    private func apply() throws {
        // Recording wins (Sounds is blocked then), and Sounds' exclusive use covers the monitor's playback.
        let use = uses[.monitor] == .record ? .record : uses[.sounds] ?? uses[.monitor]
        guard let use, use != applied else { return }
        switch use {
        case .play: try client.setCategory(.playback, options: [])
        case .playMixed: try client.setCategory(.playback, options: .mixWithOthers)
        case .playDucking: try client.setCategory(.playback, options: .duckOthers)
        case .record: try client.setCategory(.record, options: [])
        }
        applied = use
    }
}
