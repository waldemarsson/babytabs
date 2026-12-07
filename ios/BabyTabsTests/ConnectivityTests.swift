import Testing
@testable import BabyTabs

@MainActor
struct ConnectivityTests {
    @Test func aSourceDrivesIsOnline() {
        let connectivity = Connectivity()
        #expect(connectivity.isOnline)
        connectivity.update(false)
        #expect(!connectivity.isOnline)
        connectivity.update(true)
        #expect(connectivity.isOnline)
    }

    @Test func theDebugSeamForcesOffline() {
        #expect(!Connectivity.system(arguments: ["BabyTabs", "-babytabs-force-offline"]).isOnline)
    }
}
