import Foundation
import Network
import Observation

/// Whether the device has any network path (PWA `online.svelte.ts`), which drives the offline
/// banner and the disabled timer controls. It never says the API is reachable: with the VPN off the
/// phone is online while every request fails; that is `Reachability`'s question.
@Observable
final class Connectivity {
    private(set) var isOnline: Bool
    @ObservationIgnored private var monitor: NWPathMonitor?

    init(isOnline: Bool = true) {
        self.isOnline = isOnline
    }

    /// The device's network path: `.satisfied` is online. Debug builds launched with
    /// `-babytabs-force-offline` stay offline, since the simulator can't drop the network per app.
    static func system(arguments: [String] = ProcessInfo.processInfo.arguments) -> Connectivity {
        #if DEBUG
        if arguments.contains("-babytabs-force-offline") { return Connectivity(isOnline: false) }
        #endif
        let connectivity = Connectivity()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            // Delivered on the main queue (below).
            MainActor.assumeIsolated { connectivity.update(online) }
        }
        monitor.start(queue: .main)
        connectivity.monitor = monitor
        return connectivity
    }

    func update(_ online: Bool) {
        isOnline = online
    }
}
