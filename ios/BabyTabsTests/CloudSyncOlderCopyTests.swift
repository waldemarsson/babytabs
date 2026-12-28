import BabyTabsCore
import CloudKit
import Foundation
import SwiftUI
import Testing
import UIKit

@testable import BabyTabs

// SWF-208: the drawer stayed on the side from before a switch, while the stored feed was right.

/// This iPhone's household with one baby, synced; `other` is the other parent's.
@MainActor
private struct Phones {
    let start = try! Date("2026-07-15T08:00:00Z", strategy: .iso8601)
    let cloud = InMemoryCloud()
    let mine: SyncPeer
    let other: SyncPeer
    let baby: Baby
    let zone: CKRecordZone.ID

    init() async throws {
        mine = try await SyncPeer("Alex", cloud: cloud, now: start)
        baby = try mine.env.seedBaby(name: "Test Baby", birthDate: "2026-06-01")
        await mine.sync()
        zone = CloudRecordMapper.zoneID(for: try mine.activeHousehold())
        other = try await SyncPeer("Sam", cloud: cloud, now: start)
        cloud.share(zone: zone.zoneName, with: "Sam")
        await other.manager.handleAcceptedShare(zoneID: zone)
    }

    func advance(_ seconds: TimeInterval) {
        mine.advance(seconds)
        other.advance(seconds)
    }

    /// The other parent's change reaches this iPhone.
    func syncFromOther() async {
        await other.sync()
        await mine.sync()
    }

    func cloudCopy(_ name: String) throws -> CKRecord { try #require(cloud.record(name, zone: zone.zoneName)) }

    func stored(_ name: String) throws -> CKRecord {
        try #require(
            mine.manager.recordToSave(CKRecord.ID(recordName: name, zoneID: zone), scope: .private))
    }
}

@MainActor
struct OlderCloudCopyTests {
    enum Kind: CaseIterable { case household, baby, event, leapMark }

    /// Version 1 of a `kind` record, synced from this iPhone, then version 2: v1's copy and the record name.
    private func twoVersions(_ kind: Kind, _ phones: Phones) async throws -> (name: String, old: CKRecord) {
        let store = phones.mine.store
        let name: String
        let edit: () throws -> Void
        switch kind {
        case .household:
            name = CloudRecordMapper.recordName(household: try phones.mine.activeHousehold().id)
            edit = {
                var preferences = try #require(try store.household()?.preferences)
                preferences.trackDiaper = false
                _ = try store.updatePreferences(preferences)
            }
        case .baby:
            name = CloudRecordMapper.recordName(baby: phones.baby.id)
            edit = {
                _ = try store.updateBaby(
                    id: phones.baby.id, name: "Renamed", birthDate: "2026-06-01", dueDate: nil, avatarColor: .sage)
            }
        case .event:
            let feed = try #require(UUID(uuidString: store.startBreast(babyId: phones.baby.id, side: .right).eventId))
            name = "event-\(feed.uuidString.lowercased())"
            edit = { _ = try store.switchBreast(eventId: feed) }
        case .leapMark:
            _ = try store.setLeapMark(babyId: phones.baby.id, leapNumber: 1, mark: .inProgress)
            name = CloudRecordMapper.recordName(leapMarkBaby: phones.baby.id, leapNumber: 1)
            edit = { _ = try store.setLeapMark(babyId: phones.baby.id, leapNumber: 1, mark: .completed) }
        }
        await phones.mine.sync()
        let old = try phones.cloudCopy(name)
        phones.advance(60)
        try edit()
        await phones.mine.sync()
        return (name, old)
    }

    /// AC6.
    @Test(arguments: Kind.allCases)
    func anOlderCopyChangesNothing(kind: Kind) async throws {
        let phones = try await Phones()
        let (name, old) = try await twoVersions(kind, phones)
        let before = try phones.stored(name)
        #expect(!CloudConflictResolver.sameValues(before, old))

        phones.mine.manager.didFetch(records: [old], deletions: [], scope: .private)

        let after = try phones.stored(name)
        #expect(CloudConflictResolver.sameValues(after, before))
        #expect(after.modificationDate == before.modificationDate)
    }

    /// AC7: iCloud's dates decide, not the phones'.
    @Test func aNewerCopyFromASlowClockArrives() async throws {
        let phones = try await Phones()
        phones.mine.advance(600)
        _ = try phones.mine.store.updateBaby(
            id: phones.baby.id, name: "Mine", birthDate: "2026-06-01", dueDate: nil, avatarColor: .sage)
        await phones.mine.sync()
        await phones.other.sync()
        // Ten minutes behind.
        _ = try phones.other.store.updateBaby(
            id: phones.baby.id, name: "Other", birthDate: "2026-06-01", dueDate: nil, avatarColor: .sage)
        await phones.syncFromOther()
        #expect(try phones.mine.store.household()?.babies.first?.name == "Other")
    }

    /// AC7: without a date on either side there is nothing to compare.
    @Test(arguments: [true, false])
    func aCopyWithoutAComparableDateArrives(storedHasDate: Bool) async throws {
        let phones = try await Phones()
        let name = CloudRecordMapper.recordName(baby: phones.baby.id)
        func undated(_ babyName: String) throws -> CKRecord {
            let record = CKRecord(
                recordType: CloudSchema.RecordType.baby, recordID: CKRecord.ID(recordName: name, zoneID: phones.zone))
            let source = try phones.cloudCopy(name)
            for key in source.allKeys() { record[key] = source[key] }
            record[CloudSchema.Field.name] = babyName
            return record
        }
        if !storedHasDate {
            phones.mine.manager.didFetch(records: [try undated("Undated")], deletions: [], scope: .private)
            #expect(try phones.stored(name).modificationDate == nil)
        }
        let fetched = storedHasDate ? try undated("Fetched") : try undated("Fetched").modified(at: .distantPast)
        phones.mine.manager.didFetch(records: [fetched], deletions: [], scope: .private)
        #expect(try phones.mine.store.household()?.babies.first?.name == "Fetched")
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
final class SyncedBreastfeedDrawerTests {
    private var window: UIWindow?

    isolated deinit { window?.isHidden = true }

    /// The drawer on this iPhone's screen, with a feed that runs on the right.
    private func openDrawer(_ phones: Phones) async throws -> (feed: UUID, today: TodayStore, model: BreastfeedModel) {
        let peer = phones.mine
        let session = AppSession(store: peer.store, profile: peer.env.profile, sync: peer.manager)
        let feed = try #require(UUID(uuidString: peer.store.startBreast(babyId: phones.baby.id, side: .right).eventId))
        await peer.sync()
        await phones.other.sync()
        let now = phones.start
        let today = TodayStore(session: session, defaults: peer.env.defaults, clock: { now })
        await today.start()
        let model = BreastfeedModel(store: today)
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(
            rootView: BreastfeedView(store: today, format: TodayFormat(language: "en"), logBottle: nil, model: model))
        window.makeKeyAndVisible()
        self.window = window
        await expect("the drawer opens on the right") { self.running(model)?.currentSide == .right }
        return (feed, today, model)
    }

    private func running(_ model: BreastfeedModel) -> BreastSession? {
        if case .running(let session) = model.phase { session } else { nil }
    }

    private func expect(
        _ what: Comment, sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool
    ) async {
        for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(condition(), what, sourceLocation: sourceLocation)
    }

    /// AC4: only the sync tells the drawer.
    @Test func aSyncedSwitchPauseAndResumeShowInTheOpenDrawer() async throws {
        let phones = try await Phones()
        let (feed, _, model) = try await openDrawer(phones)

        phones.advance(220)
        let switched = try phones.other.store.switchBreast(eventId: feed)
        await phones.syncFromOther()
        await expect("the switch shows") { self.running(model) == switched }
        #expect(running(model)?.currentSide == .left && running(model)?.rightMinutes == 4)

        phones.advance(180)
        let paused = try phones.other.store.pauseBreast(eventId: feed)
        await phones.syncFromOther()
        await expect("the pause shows") { self.running(model) == paused }

        phones.advance(60)
        let resumed = try phones.other.store.resumeBreast(eventId: feed, side: .right)
        await phones.syncFromOther()
        await expect("the resume shows") { self.running(model) == resumed }
    }

    /// AC5. `.gone` is what closes the drawer.
    @Test(arguments: [true, false])
    func aFeedThatEndedElsewhereClosesTheDrawer(deleted: Bool) async throws {
        let phones = try await Phones()
        let (feed, _, model) = try await openDrawer(phones)
        phones.advance(300)
        if deleted {
            try phones.other.store.deleteEvent(eventId: feed)
        } else {
            _ = try phones.other.store.finishBreast(eventId: feed)
        }
        await phones.syncFromOther()
        await expect("the drawer closes") { model.phase == .gone }
    }

    /// AC5.
    @Test func aSyncLeavesTheSavedConfirmationUp() async throws {
        let phones = try await Phones()
        let (_, today, model) = try await openDrawer(phones)
        phones.advance(300)
        await model.finish()
        let saved = model.phase
        guard case .saved = saved else {
            Issue.record("Finish didn't save")
            return
        }
        let before = today.session.syncGeneration
        _ = try phones.other.store.logDiaper(babyId: phones.baby.id, pee: true, poop: false, size: .small)
        await phones.syncFromOther()
        #expect(today.session.syncGeneration > before)
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.phase == saved)
    }

    /// AC6, with her times: right 3:40, left 3 min, and an older copy as she comes back.
    @Test func anOlderCopyLeavesTheDrawerOnTheNewSide() async throws {
        let phones = try await Phones()
        let (feed, _, model) = try await openDrawer(phones)
        let old = try phones.cloudCopy("event-\(feed.uuidString.lowercased())")
        phones.advance(220)
        await model.perform(.switch)
        await phones.mine.sync()
        phones.advance(180)

        phones.mine.manager.didFetch(records: [old], deletions: [], scope: .private)
        await model.reload()

        #expect(running(model)?.currentSide == .left)
        await model.finish()
        #expect(model.phase == .saved(.init(durationMinutes: 7, leftMinutes: 3, rightMinutes: 4)))
    }

    /// A sync that lands with the tap keeps both.
    @Test func aSyncDuringATapKeepsTheTap() async throws {
        let phones = try await Phones()
        let (_, today, model) = try await openDrawer(phones)
        phones.advance(220)
        _ = try phones.other.store.logDiaper(babyId: phones.baby.id, pee: true, poop: false, size: .small)
        await phones.other.sync()
        let before = today.session.syncGeneration

        async let tap: Void = model.perform(.switch)
        async let sync: Void = phones.mine.sync()
        _ = await (tap, sync)

        #expect(today.session.syncGeneration > before)
        try await Task.sleep(for: .milliseconds(200))
        #expect(running(model)?.currentSide == .left)
        #expect(model.pending == nil && model.error == nil)
    }
}
