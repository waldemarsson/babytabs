import CryptoKit
import Foundation

/// Proves that two iPhones belong to the same household (SWF-154). Both secrets come from the household
/// ID, so nothing has to be exchanged; someone removed from the household keeps them.
public struct MonitorKey: Sendable {
    /// The pre-shared key for the encrypted connection. Never log or advertise it.
    public let preSharedKey: SymmetricKey
    /// Separate from `preSharedKey`, so the public tag reveals nothing about the connection's key.
    private let tagKey: SymmetricKey

    private static let nonceLength = 16

    public init(householdId: UUID) {
        let secret = SymmetricKey(data: withUnsafeBytes(of: householdId.uuid) { Data($0) })
        func derive(_ purpose: String) -> SymmetricKey {
            HKDF<SHA256>.deriveKey(
                inputKeyMaterial: secret, salt: Data("babytabs.monitor.v1".utf8), info: Data(purpose.utf8),
                outputByteCount: 32)
        }
        preSharedKey = derive("connection")
        tagKey = derive("bonjour-tag")
    }

    /// A tag to advertise over Bonjour: a fresh random nonce, then its keyed hash. Only the household can
    /// recognise it. It's a hint for finding the right iPhone; the connection's key is what keeps others out.
    public func makeTag() -> Data {
        tag(nonce: Data((0..<Self.nonceLength).map { _ in UInt8.random(in: .min ... .max) }))
    }

    func tag(nonce: Data) -> Data {
        nonce + Data(HMAC<SHA256>.authenticationCode(for: nonce, using: tagKey))
    }

    public func recognizes(tag: Data) -> Bool {
        guard tag.count == Self.nonceLength + SHA256.byteCount else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(
            tag.dropFirst(Self.nonceLength), authenticating: tag.prefix(Self.nonceLength), using: tagKey)
    }
}
