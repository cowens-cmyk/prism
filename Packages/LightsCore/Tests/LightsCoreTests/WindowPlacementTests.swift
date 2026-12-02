import CoreGraphics
import Testing
@testable import LightsCore

struct WindowPlacementTests {
    // Two 2560×1440 monitors side by side; the left is the main one, with the
    // menu bar (25 pt) and the Dock (70 pt) on it.
    let left = WindowPlacement.Display(
        frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 0, y: 70, width: 2560, height: 1345))
    let right = WindowPlacement.Display(
        frame: CGRect(x: 2560, y: 0, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 2560, y: 0, width: 2560, height: 1415))
    var both: [WindowPlacement.Display] { [left, right] }

    @Test func rightmostIsFurthestRightWhicheverIsMain() {
        #expect(WindowPlacement.rightmost(both) == right)
        // Swapped after a restart: the main display is now on the right.
        let mainOnRight = WindowPlacement.Display(frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
                                                  visibleFrame: CGRect(x: 0, y: 70, width: 2560, height: 1345))
        let leftOfMain = WindowPlacement.Display(frame: CGRect(x: -2560, y: 0, width: 2560, height: 1440),
                                                 visibleFrame: CGRect(x: -2560, y: 0, width: 2560, height: 1415))
        #expect(WindowPlacement.rightmost([mainOnRight, leftOfMain]) == mainOnRight)
    }

    @Test func alreadyOnTheRightStaysPut() {
        let window = CGRect(x: 3000, y: 200, width: 1240, height: 900)
        #expect(WindowPlacement.target(for: window, displays: both) == nil)
        #expect(WindowPlacement.target(for: right.visibleFrame, displays: both) == nil)
    }

    @Test func oneDisplayDoesNothing() {
        #expect(WindowPlacement.target(for: CGRect(x: 100, y: 100, width: 1240, height: 900), displays: [left]) == nil)
        #expect(WindowPlacement.target(for: .zero, displays: []) == nil)
    }

    @Test func aFullWindowFillsTheRightDisplay() {
        #expect(WindowPlacement.target(for: left.visibleFrame, displays: both) == right.visibleFrame)
        // Dragged nearly to the edges counts as full.
        let nearlyFull = left.visibleFrame.insetBy(dx: 6, dy: 6)
        #expect(WindowPlacement.target(for: nearlyFull, displays: both) == right.visibleFrame)
        // macOS's Fill tiling on the booth Mac: 30 pt short at the top.
        let tiled = CGRect(x: 0, y: 70, width: 2560, height: 1315)
        #expect(WindowPlacement.fills(tiled, left))
        // Half the display is not full.
        #expect(!WindowPlacement.fills(CGRect(x: 0, y: 70, width: 1280, height: 1345), left))
    }

    @Test func aSmallerWindowKeepsItsSizeAndPlace() throws {
        // 100 pt in from the left and 50 pt down from the top of the visible area.
        let window = CGRect(x: 100, y: 1415 - 50 - 900, width: 1240, height: 900)
        let moved = try #require(WindowPlacement.target(for: window, displays: both))
        #expect(moved.size == window.size)
        #expect(moved.origin == CGPoint(x: 2660, y: 465))
    }

    @Test func aWindowTooBigForTheNewDisplayShrinksToFit() throws {
        let small = WindowPlacement.Display(frame: CGRect(x: 2560, y: 0, width: 1440, height: 900),
                                            visibleFrame: CGRect(x: 2560, y: 0, width: 1440, height: 875))
        let window = CGRect(x: 50, y: 200, width: 1800, height: 1000)
        let moved = try #require(WindowPlacement.target(for: window, displays: [left, small]))
        #expect(small.visibleFrame.contains(moved))
        #expect(moved.width == 1440 && moved.height == 875)
    }

    @Test func aWindowOffEveryDisplayLandsOnTheRight() throws {
        let lost = CGRect(x: -4000, y: 300, width: 1240, height: 900)
        let moved = try #require(WindowPlacement.target(for: lost, displays: both))
        #expect(right.visibleFrame.contains(moved))
        #expect(moved.size == lost.size)
    }

    @Test func aWindowStraddlingGoesWithItsLargerPart() throws {
        // Mostly on the left: moves.
        let mostlyLeft = CGRect(x: 1800, y: 200, width: 1240, height: 900)
        let moved = try #require(WindowPlacement.target(for: mostlyLeft, displays: both))
        #expect(right.visibleFrame.contains(moved))
        // Mostly on the right: stays.
        #expect(WindowPlacement.target(for: CGRect(x: 2400, y: 200, width: 1240, height: 900), displays: both) == nil)
    }
}
