import BabyTabsCore
import CryptoKit
import Foundation
import Network
import dnssd
import os

/// One encrypted connection between two iPhones of the household. Greets by itself: `ready` means the
/// other side runs the same protocol version.
protocol MonitorLink: AnyObject {
    var onEvent: (MonitorLinkEvent) -> Void { get set }
    func start()
    func send(_ message: MonitorMessage)
    /// Sends what is under way, then closes; gives up at once if it never connected. No more events after this.
    func close()
}

nonisolated enum MonitorLinkEvent: Equatable {
    case ready
    case message(MonitorMessage)
    case closed
    /// The other iPhone runs another version of BabyTabs; the link is closed.
    case incompatible
}

/// Something that runs until cancelled: advertising or browsing.
protocol MonitorActivity: AnyObject {
    func cancel()
}

nonisolated enum MonitorActivityFailure {
    /// Local Network is off for BabyTabs, or iOS is still asking.
    case denied
    /// It ended and needs a new start.
    case failed
}

/// Finding and connecting the two iPhones (SWF-155), so tests can do without Bonjour.
protocol MonitorNetwork: AnyObject {
    /// `onReady` means that parents can find it; it can come again, e.g. on another network.
    func advertise(
        key: MonitorKey, onReady: @escaping @MainActor () -> Void,
        onFailure: @escaping @MainActor (MonitorActivityFailure) -> Void,
        onLink: @escaping @MainActor (any MonitorLink) -> Void
    ) -> any MonitorActivity
    /// Reports every baby station of this household, each time the list changes.
    func browse(
        key: MonitorKey, onChange: @escaping @MainActor ([NWEndpoint]) -> Void,
        onFailure: @escaping @MainActor (MonitorActivityFailure) -> Void
    ) -> any MonitorActivity
    func connect(to endpoint: NWEndpoint, key: MonitorKey) -> any MonitorLink
}

/// Bonjour and TLS 1.2 with a pre-shared key, over Wi-Fi and, when iOS allows it, straight between the
/// iPhones. Bonjour carries only a random name and a tag that the household alone recognises.
final class BonjourMonitorNetwork: MonitorNetwork {
    nonisolated static let serviceType = "_babytabs-mon._tcp"
    static let tagKey = "t"

    func advertise(
        key: MonitorKey, onReady: @escaping @MainActor () -> Void,
        onFailure: @escaping @MainActor (MonitorActivityFailure) -> Void,
        onLink: @escaping @MainActor (any MonitorLink) -> Void
    ) -> any MonitorActivity {
        guard let listener = try? NWListener(using: Self.parameters(key: key)) else {
            // Asynchronously, like every other failure.
            Task { onFailure(.failed) }
            return CancelledActivity()
        }
        listener.service = Self.service(key: key)
        return ListenerActivity(
            listener, onReady: { _ in onReady() }, onFailure: onFailure, onLink: onLink)
    }

    func browse(
        key: MonitorKey, onChange: @escaping @MainActor ([NWEndpoint]) -> Void,
        onFailure: @escaping @MainActor (MonitorActivityFailure) -> Void
    ) -> any MonitorActivity {
        BrowserActivity(key: key, onChange: onChange, onFailure: onFailure)
    }

    func connect(to endpoint: NWEndpoint, key: MonitorKey) -> any MonitorLink {
        TLSMonitorLink(NWConnection(to: endpoint, using: Self.parameters(key: key)))
    }

    static func service(key: MonitorKey) -> NWListener.Service {
        NWListener.Service(
            name: UUID().uuidString, type: serviceType,
            txtRecord: NWTXTRecord([tagKey: key.makeTag().base64EncodedString()]))
    }

    static func isHousehold(_ metadata: NWBrowser.Result.Metadata, key: MonitorKey) -> Bool {
        guard case .bonjour(let record) = metadata, let tag = record[tagKey].flatMap({ Data(base64Encoded: $0) })
        else { return false }
        return key.recognizes(tag: tag)
    }

    static func parameters(key: MonitorKey) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        let secret = key.preSharedKey.withUnsafeBytes { DispatchData(bytes: $0) }
        // Sent in the clear, so it says nothing about the household.
        let identity = Data("babytabs-monitor".utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(options, secret as __DispatchData, identity as __DispatchData)
        if let suite = tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256)) {
            sec_protocol_options_append_tls_ciphersuite(options, suite)
        }
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    static func failure(_ error: NWError) -> MonitorActivityFailure {
        if case .dns(let code) = error, code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied) { return .denied }
        return .failed
    }

    private final class CancelledActivity: MonitorActivity {
        func cancel() {}
    }
}

/// A listener that hands over each new connection as a link.
final class ListenerActivity: MonitorActivity {
    private let listener: NWListener

    init(
        _ listener: NWListener, onReady: @escaping @MainActor (NWEndpoint.Port?) -> Void,
        onFailure: @escaping @MainActor (MonitorActivityFailure) -> Void,
        onLink: @escaping @MainActor (any MonitorLink) -> Void
    ) {
        self.listener = listener
        listener.stateUpdateHandler = { [weak listener] state in
            MainActor.assumeIsolated {
                switch state {
                // With Bonjour, nobody can find it before the service is registered (below).
                case .ready: if let listener, listener.service == nil { onReady(listener.port) }
                // Without a network the listener waits by itself; only a refusal needs telling.
                case .waiting(let error):
                    if BonjourMonitorNetwork.failure(error) == .denied { onFailure(.denied) }
                case .failed(let error): onFailure(BonjourMonitorNetwork.failure(error))
                default: break
                }
            }
        }
        listener.serviceRegistrationUpdateHandler = { [weak listener] change in
            MainActor.assumeIsolated { if case .add = change { onReady(listener?.port) } }
        }
        listener.newConnectionHandler = { connection in
            MainActor.assumeIsolated { onLink(TLSMonitorLink(connection)) }
        }
        listener.start(queue: .main)
    }

    func cancel() {
        listener.stateUpdateHandler = nil
        listener.serviceRegistrationUpdateHandler = nil
        listener.newConnectionHandler = nil
        listener.cancel()
    }
}

private final class BrowserActivity: MonitorActivity {
    private let browser: NWBrowser

    init(
        key: MonitorKey, onChange: @escaping @MainActor ([NWEndpoint]) -> Void,
        onFailure: @escaping @MainActor (MonitorActivityFailure) -> Void
    ) {
        let parameters = NWParameters()
        parameters.includePeerToPeer = true
        browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: BonjourMonitorNetwork.serviceType, domain: nil), using: parameters)
        browser.stateUpdateHandler = { state in
            MainActor.assumeIsolated {
                switch state {
                case .waiting(let error):
                    if BonjourMonitorNetwork.failure(error) == .denied { onFailure(.denied) }
                case .failed(let error): onFailure(BonjourMonitorNetwork.failure(error))
                default: break
                }
            }
        }
        browser.browseResultsChangedHandler = { results, _ in
            MainActor.assumeIsolated {
                onChange(
                    results.filter { BonjourMonitorNetwork.isHousehold($0.metadata, key: key) }.map(\.endpoint))
            }
        }
        browser.start(queue: .main)
    }

    func cancel() {
        browser.stateUpdateHandler = nil
        browser.browseResultsChangedHandler = nil
        browser.cancel()
    }
}

/// `NWConnection` behind `MonitorLink`, with every callback on the main queue. Anything but the
/// protocol's own messages, in its own order, closes it.
final class TLSMonitorLink: MonitorLink {
    /// iOS may still find a way through while it waits; after this long, whoever wants the link tries again.
    static let waitingGrace: Duration = .seconds(2)

    var onEvent: (MonitorLinkEvent) -> Void = { _ in }

    private let connection: NWConnection
    private var hasStarted = false
    private var hasGreeted = false
    private var waiting: Task<Void, Never>?
    private var isClosed = false

    init(_ connection: NWConnection) {
        self.connection = connection
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch state {
                case .ready:
                    self.waiting?.cancel()
                    self.waiting = nil
                    guard !self.hasStarted else { return }
                    self.hasStarted = true
                    self.send(.hello)
                    self.receiveHeader()
                case .waiting(let error): self.wait(error)
                case .failed(let error): self.finish(.closed, "failed, \(Self.code(error))")
                case .cancelled: self.finish(.closed, "cancelled")
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    func send(_ message: MonitorMessage) {
        guard !isClosed, let data = try? message.encoded() else { return }
        connection.send(content: data, completion: .idempotent)
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        waiting?.cancel()
        onEvent = { _ in }
        connection.stateUpdateHandler = nil
        // Before `ready` nothing can be sent, so waiting for the last message would keep it alive for good.
        guard connection.state == .ready else { return connection.cancel() }
        let connection = connection
        connection.send(
            content: nil, contentContext: .finalMessage, isComplete: true,
            completion: .contentProcessed { _ in connection.cancel() })
    }

    private func wait(_ error: NWError) {
        guard waiting == nil else { return }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: Self.waitingGrace)
            guard !Task.isCancelled else { return }
            self?.finish(.closed, "waiting, \(Self.code(error))")
        }
    }

    /// The error's number only: its description may name an endpoint.
    private static func code(_ error: NWError) -> String {
        switch error {
        case .posix(let code): "posix \(code.rawValue)"
        case .dns(let code): "dns \(code)"
        case .tls(let status): "tls \(status)"
        default: "other error"
        }
    }

    private func finish(_ event: MonitorLinkEvent, _ reason: String) {
        guard !isClosed else { return }
        MonitorLog.log.notice("Connection ended: \(reason, privacy: .public)")
        let report = onEvent
        // `incompatible`: our own hello is on its way, so the other iPhone can tell as well.
        close()
        report(event)
    }

    private func receiveHeader() {
        receive(MonitorMessage.headerLength) { link, header in
            guard let length = try? MonitorMessage.bodyLength(header: header) else {
                return link.finish(.closed, "closed, invalid message")
            }
            link.receive(length) { link, body in link.received(body) }
        }
    }

    private func received(_ body: Data) {
        do {
            let message = try MonitorMessage(body: body)
            if hasGreeted {
                onEvent(.message(message))
            } else if message == .hello {
                hasGreeted = true
                onEvent(.ready)
            } else {
                return finish(.closed, "closed, no hello")
            }
            if !isClosed { receiveHeader() }
        } catch .unsupportedVersion {
            finish(.incompatible, "closed, other version")
        } catch {
            finish(.closed, "closed, invalid message")
        }
    }

    private func receive(_ count: Int, then handle: @escaping @MainActor (TLSMonitorLink, Data) -> Void) {
        connection.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self] data, _, _, error in
            MainActor.assumeIsolated {
                guard let self, !self.isClosed else { return }
                // Short or missing: the other side closed, or the connection broke.
                guard let data, data.count == count else {
                    return self.finish(
                        .closed, error.map { "failed, \(Self.code($0))" } ?? "closed by the other iPhone")
                }
                handle(self, data)
            }
        }
    }
}
