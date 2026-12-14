import CoreGraphics
import Testing
@testable import LightsCore

/// A picture made of horizontal bands, each a colour and a share of the height.
private func bands(_ parts: [(r: Double, g: Double, b: Double, share: Double)]) -> CGImage {
    let width = 320, height = 180
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    var y = 0.0
    for part in parts {
        context.setFillColor(red: part.r, green: part.g, blue: part.b, alpha: 1)
        let h = part.share * Double(height)
        context.fill(CGRect(x: 0, y: y, width: Double(width), height: h + 1))
        y += h
    }
    return context.makeImage()!
}

private func isBlue(_ c: LightColor) -> Bool { c.blue > 0.9 && c.red < 0.3 && c.green < 0.5 }
private func isRed(_ c: LightColor) -> Bool { c.red > 0.9 && c.green < 0.3 && c.blue < 0.3 }
private func isGreen(_ c: LightColor) -> Bool { c.green > 0.9 && c.red < 0.3 && c.blue < 0.3 }

struct GroupColorTests {
    @Test func blueAndWhiteGivesBothWithBlueFirst() {
        let image = bands([(0, 0.2, 1, 0.6), (1, 1, 1, 0.4)])
        let colors = ImagePalette.groupColors(in: image)
        #expect(colors.count == 2)
        #expect(isBlue(colors[0]))
        #expect(colors[1] == .white)
    }

    @Test func threeColoursGiveThree() {
        let image = bands([(1, 0, 0, 0.4), (0, 0.2, 1, 0.35), (0, 1, 0, 0.25)])
        let colors = ImagePalette.groupColors(in: image)
        #expect(colors.count == 3)
        #expect(isRed(colors[0]))
        #expect(isBlue(colors[1]))
        #expect(isGreen(colors[2]))
    }

    @Test func theFirstColourIsTheOneMatchingAlwaysUsed() {
        for image in [bands([(0, 0.2, 1, 0.6), (1, 1, 1, 0.4)]),
                      bands([(1, 0, 0, 0.4), (0, 0.2, 1, 0.35), (0, 1, 0, 0.25)]),
                      bands([(0.6, 0, 1, 0.3), (0.05, 0.05, 0.05, 0.7)])] {
            #expect(ImagePalette.groupColors(in: image).first == ImagePalette.vividColors(in: image).first)
        }
    }

    @Test func oneColourOnDarkGivesOne() {
        let image = bands([(0.6, 0, 1, 0.3), (0.05, 0.05, 0.05, 0.7)])
        #expect(ImagePalette.groupColors(in: image).count == 1)
    }

    @Test func blackAndWhiteGivesNothing() {
        let image = bands([(1, 1, 1, 0.5), (0, 0, 0, 0.5)])
        #expect(ImagePalette.groupColors(in: image).isEmpty)
    }

    @Test func aSmallFlareDoesNotGetAGroup() {
        // 3% red on blue: too little to light a group.
        let image = bands([(0, 0.2, 1, 0.97), (1, 0, 0, 0.03)])
        #expect(ImagePalette.groupColors(in: image).count == 1)
        // A few white words (5%) don't either.
        let words = bands([(0, 0.2, 1, 0.95), (1, 1, 1, 0.05)])
        #expect(ImagePalette.groupColors(in: words).count == 1)
    }

    @Test func orangePinkAndPurpleAreThreeColours() {
        // This week's Song 4: orange into pink into purple. Pink and purple
        // are 30° apart, which once counted as one colour.
        let image = bands([(1, 0.33, 0.1, 0.56), (1, 0.35, 0.74, 0.25), (0.93, 0.25, 1, 0.19)])
        #expect(ImagePalette.groupColors(in: image).count == 3)
    }

    @Test func twoShadesOfOneColourAreOneColour() {
        // Blue and a slightly purpler blue, 15° apart.
        let image = bands([(0, 0.2, 1, 0.5), (0.05, 0, 1, 0.5)])
        #expect(ImagePalette.groupColors(in: image).count == 1)
    }
}

struct SlimparColorsTests {
    let blue = LightColor(red: 0, green: 0.2, blue: 1)
    let red = LightColor(red: 1, green: 0, blue: 0)
    let green = LightColor(red: 0, green: 1, blue: 0)

    @Test func oneColourGoesEverywhere() throws {
        let colors = try #require(SlimparColors.fromBackground([blue], perGroup: true))
        #expect(colors.isSingle)
        for id in SlimparColors.groupOrder { #expect(colors.color(for: id) == blue) }
    }

    @Test func twoColoursPutTheSecondOnTheFloor() throws {
        let colors = try #require(SlimparColors.fromBackground([blue, .white], perGroup: true))
        #expect(colors.color(for: SlimparColors.screen) == blue)
        #expect(colors.color(for: SlimparColors.ceiling) == blue)
        #expect(colors.color(for: SlimparColors.floor) == .white)
        #expect(!colors.isSingle)
    }

    @Test func threeColoursGiveEachGroupOne() throws {
        let colors = try #require(SlimparColors.fromBackground([red, blue, green], perGroup: true))
        #expect(colors.color(for: SlimparColors.screen) == red)
        #expect(colors.color(for: SlimparColors.ceiling) == blue)
        #expect(colors.color(for: SlimparColors.floor) == green)
    }

    @Test func perGroupOffIsOneColourLikeBefore() throws {
        let colors = try #require(SlimparColors.fromBackground([red, blue, green], perGroup: false))
        #expect(colors == SlimparColors(red))
        #expect(SlimparColors.fromBackground([], perGroup: true) == nil)
    }

    @Test func aCueTakesEachGroupsColourAndKeepsItsLevels() {
        var cue = Cue(name: "Song 1", screensPosition: "song1")
        cue.looks["screenSlimpars"] = GroupLook(color: .white, level: 0.1)
        cue.looks["ceilingSlimpars"] = GroupLook(color: .white, level: 0.1)
        cue.looks["floorSlimpars"] = GroupLook(color: .white, level: 0)
        cue.looks["wallWash"] = GroupLook(color: red, level: 1)
        let colors = SlimparColors(blue, byGroup: [SlimparColors.floor: .white, SlimparColors.ceiling: green])
        let lit = cue.withSlimparColors(colors, rig: .hope)
        #expect(lit.looks["screenSlimpars"] == GroupLook(color: blue, level: 0.1))
        #expect(lit.looks["ceilingSlimpars"] == GroupLook(color: green, level: 0.1))
        #expect(lit.looks["floorSlimpars"] == GroupLook(color: .white, level: 0))
        #expect(lit.looks["wallWash"] == GroupLook(color: red, level: 1))
        // The single-colour path is the same as before.
        #expect(cue.withSlimparColors(SlimparColors(blue), rig: .hope) == cue.withSlimparColor(blue, rig: .hope))
    }

    @Test func summaryNamesEachGroupOnlyWhenTheyDiffer() {
        #expect(SlimparColors(red).summary == "#FF0000")
        let two = SlimparColors.fromBackground([red, .white], perGroup: true)!
        #expect(two.summary == "Screen #FF0000, Ceiling #FF0000, Floor #FFFFFF")
    }
}
