import Foundation
import Testing
@testable import Ghostty

struct WorkspaceParkingTests {
    let first = UUID()
    let second = UUID()
    let third = UUID()

    @Test func surfacesOnScreenAreLeftAlone() {
        var parking = WorkspaceParking()
        let change = parking.update(all: [first, second], onScreen: [first, second])
        #expect(change == .init())
    }

    @Test func switchingTabsParksTheOldAndUnparksTheNew() {
        var parking = WorkspaceParking()
        #expect(parking.update(all: [first, second], onScreen: [first]) == .init(park: [second]))
        #expect(parking.update(all: [first, second], onScreen: [second]) == .init(park: [first], unpark: [second]))
    }

    @Test func eachSurfaceIsToldOncePerChange() {
        var parking = WorkspaceParking()
        _ = parking.update(all: [first, second], onScreen: [first])
        // A split added on screen changes nothing for the hidden tab.
        #expect(parking.update(all: [first, second, third], onScreen: [first, third]) == .init())
    }

    @Test func restoredHiddenTabsAreParkedBeforeTheyAreEverShown() {
        var parking = WorkspaceParking()
        #expect(parking.update(all: [first, second, third], onScreen: [first]) == .init(park: [second, third]))
    }

    @Test func theEmptyStateParksEverything() {
        var parking = WorkspaceParking()
        #expect(parking.update(all: [first, second], onScreen: []) == .init(park: [first, second]))
    }

    @Test func aSurfaceClosedWhileHiddenIsForgotten() {
        var parking = WorkspaceParking()
        _ = parking.update(all: [first, second], onScreen: [first])
        _ = parking.update(all: [first], onScreen: [first])
        #expect(parking.parked.isEmpty)
    }
}
