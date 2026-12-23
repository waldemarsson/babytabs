import CryptoKit
import Foundation
import Testing

@testable import BabyTabsCore

/// SWF-154: how household iPhones recognise each other.
@Suite struct MonitorKeyTests {
    private static let household = UUID(uuidString: "00000000-0000-0000-0000-00000000E15A")!
    private static let other = UUID(uuidString: "00000000-0000-0000-0000-00000000E15B")!
    private let key = MonitorKey(householdId: household)
    private let otherKey = MonitorKey(householdId: other)

    private static func bytes(_ key: SymmetricKey) -> Data { key.withUnsafeBytes { Data($0) } }

    @Test func theHouseholdDecidesTheKey() {
        #expect(key.preSharedKey == MonitorKey(householdId: Self.household).preSharedKey)
        #expect(key.preSharedKey != otherKey.preSharedKey)
        #expect(key.preSharedKey.bitCount == 256)
    }

    @Test func theTagRevealsNeitherKeyNorHousehold() {
        let tag = key.makeTag()
        let secret = Self.bytes(key.preSharedKey)
        #expect(tag.suffix(32) != secret)
        // Nor is the tag just the connection's key applied to the nonce.
        #expect(tag.suffix(32) != Data(HMAC<SHA256>.authenticationCode(for: tag.prefix(16), using: key.preSharedKey)))
        #expect(tag.range(of: withUnsafeBytes(of: Self.household.uuid) { Data($0) }) == nil)
    }

    @Test func theTagChangesWithItsNonce() {
        let first = key.tag(nonce: Data(repeating: 1, count: 16))
        #expect(first == key.tag(nonce: Data(repeating: 1, count: 16)))
        #expect(first.suffix(32) != key.tag(nonce: Data(repeating: 2, count: 16)).suffix(32))
        #expect(key.makeTag() != key.makeTag())
    }

    @Test func onlyTheHouseholdRecognizesTheTag() {
        let tag = key.makeTag()
        #expect(MonitorKey(householdId: Self.household).recognizes(tag: tag))
        #expect(!otherKey.recognizes(tag: tag))
    }

    @Test func damagedTagsAreRefused() {
        let tag = key.makeTag()
        for index in tag.indices {
            var damaged = tag
            damaged[index] ^= 1
            #expect(!key.recognizes(tag: damaged))
        }
        for count in 0..<tag.count { #expect(!key.recognizes(tag: tag.prefix(count))) }
        #expect(!key.recognizes(tag: tag + [0]))
    }

    /// Pinned, because both iPhones must derive the same key even on different app versions.
    /// The value was computed independently with Python's `hmac`.
    @Test func derivationIsStable() {
        let connection = Self.bytes(key.preSharedKey).map { String(format: "%02x", $0) }.joined()
        #expect(connection == "053808421a380576c222b5b4d1d8e6fdf3c147112a5220e7c0c83a9a00d6c1e1")
    }
}
