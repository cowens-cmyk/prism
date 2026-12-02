import Foundation

/// The colours a matching song's SlimPARs take from Screens' background: one
/// colour on every group (how matching first worked), or, for a background
/// with more than one colour, a colour per group. Each group stays one
/// colour; only the groups differ.
public struct SlimparColors: Equatable, Sendable {
    /// The background's strongest colour; any group not in `byGroup`.
    public var main: LightColor
    /// Group id → its own colour.
    public var byGroup: [String: LightColor]

    public init(_ main: LightColor, byGroup: [String: LightColor] = [:]) {
        self.main = main
        self.byGroup = byGroup
    }

    /// One colour on every group; nil stays nil (a dark background).
    public static func all(_ color: LightColor?) -> SlimparColors? {
        color.map { SlimparColors($0) }
    }

    public static let screen = "screenSlimpars"
    public static let ceiling = "ceilingSlimpars"
    public static let floor = "floorSlimpars"
    /// The order the groups take the background's colours in.
    public static let groupOrder = [screen, ceiling, floor]

    public func color(for groupID: String) -> LightColor { byGroup[groupID] ?? main }

    /// Whether every group gets the same colour.
    public var isSingle: Bool { byGroup.values.allSatisfy { $0.hex == main.hex } }

    /// The background's colours (strongest first) shared out over the
    /// groups. One colour: every group. Two: the Screen and Ceiling SlimPARs
    /// take the strongest and the Floor SlimPARs the second (a blue and white
    /// background: blue above, white below). Three: Screen, Ceiling and Floor
    /// take one each. `perGroup` off always gives one colour, the strongest.
    public static func fromBackground(_ colors: [LightColor], perGroup: Bool) -> SlimparColors? {
        guard let first = colors.first else { return nil }
        guard perGroup, colors.count > 1 else { return SlimparColors(first) }
        if colors.count == 2 {
            return SlimparColors(first, byGroup: [screen: first, ceiling: first, floor: colors[1]])
        }
        return SlimparColors(first, byGroup: [screen: first, ceiling: colors[1], floor: colors[2]])
    }

    /// "#0055FF", or each group's colour when they differ: for Claude's
    /// status and the editor.
    public var summary: String {
        guard !isSingle else { return main.hex }
        return [("Screen", Self.screen), ("Ceiling", Self.ceiling), ("Floor", Self.floor)]
            .map { "\($0.0) \(color(for: $0.1).hex)" }
            .joined(separator: ", ")
    }
}

extension Cue {
    /// This cue with each SlimPAR group in its colour from `colors`, levels
    /// as they are: a SlimPAR the cue keeps dark stays dark.
    public func withSlimparColors(_ colors: SlimparColors, rig: Rig) -> Cue {
        var cue = self
        for group in rig.groups where group.isSlimpar {
            var look = cue.look(for: group)
            look.color = colors.color(for: group.id)
            cue.set(look, for: group)
        }
        return cue
    }
}

extension ScreensAPI {
    /// A background JPEG's colours for the SlimPAR groups; nil when it won't
    /// read or is dark or black and white.
    public static func slimparColors(from jpeg: Data, perGroup: Bool) -> SlimparColors? {
        guard case .success(let image) = image(from: jpeg) else { return nil }
        let colors = perGroup ? ImagePalette.groupColors(in: image) : Array(ImagePalette.vividColors(in: image).prefix(1))
        return SlimparColors.fromBackground(colors, perGroup: perGroup)
    }
}
