import SwiftUI
import UIKit

/// Typed access to Boo Sort's tokens.json. Every value falls back to the number in tokens.json (22 Dec 2026),
/// so screens look right even where `\.theme` was not set in the environment.
///
///     @Environment(\.theme) private var theme
///     theme.palette.night            // screen background
///     theme.palette.ghost("ember")   // a family color
///     theme.palette.button(.primary) // top/mid/bottom/lip/text of a button
///     theme.booFont(.title)          // DynaPuff 24
///     theme.radiusToken("panel")     // 34
///
/// Any other token: `theme.color(path: "colors.coach.fill")`, `theme.number("timing.fly")`,
/// `theme.colorList(path: "colors.shelves.attic")`.
struct BooPalette {
    let theme: Theme

    // MARK: Ground and panels
    /// colors.night #150B36, the screen background.
    var night: Color { return pick("colors.night", "#150B36") }
    /// colors.nightDeep #0B0522, behind everything.
    var nightDeep: Color { return pick("colors.nightDeep", "#0B0522") }
    /// colors.panelTop #6A47D8 (radial gradient center of a panel).
    var panelTop: Color { return pick("colors.panelTop", "#6A47D8") }
    /// colors.panelMid #43299F ("Velvet").
    var panelMid: Color { return pick("colors.panelMid", "#43299F") }
    /// colors.panelBottom #2D1974.
    var panelBottom: Color { return pick("colors.panelBottom", "#2D1974") }
    /// colors.panelBorder #9A7CF7 (Lilac, 4 pt ring).
    var panelBorder: Color { return pick("colors.panelBorder", "#9A7CF7") }
    /// colors.panelOuter #2B1470 (outer 8 pt ring).
    var panelOuter: Color { return pick("colors.panelOuter", "#2B1470") }
    /// kit.card #33207A, flat card fill.
    var card: Color { return pick("kit.card", "#33207A") }
    /// colors.scrim rgba(10,3,32,0.68), behind panels.
    var scrim: Color { return pick("colors.scrim", "#0A0320AD") }
    /// colors.line #7D5FE0, separators, tab bar edge.
    var line: Color { return pick("colors.line", "#7D5FE0") }

    // MARK: Text and accents
    /// colors.text #FFF6E6 (Cream).
    var text: Color { return pick("colors.text", "#FFF6E6") }
    /// colors.textSoft #D3C6FF.
    var textSoft: Color { return pick("colors.textSoft", "#D3C6FF") }
    /// colors.gold #FFE07A, coin numbers, rewards.
    var gold: Color { return pick("colors.gold", "#FFE07A") }
    /// kit.accent #FFB52E (Candle).
    var candle: Color { return pick("kit.accent", "#FFB52E") }
    /// kit.success #7DF08A.
    var good: Color { return pick("kit.success", "#7DF08A") }
    /// kit.danger #FF5C7E.
    var danger: Color { return pick("kit.danger", "#FF5C7E") }
    /// colors.badge #FF3F78, red dots and "x2" caps.
    var badge: Color { return pick("colors.badge", "#FF3F78") }
    /// colors.hard top/bottom, the "Hard" tag.
    var hard: [Color] { return [pick("colors.hard.top", "#FF7A8A"), pick("colors.hard.bottom", "#E02A5A")] }
    /// colors.ribbon top/mid/bottom/lip, the pink panel title.
    var ribbon: BooButtonColors {
        return BooButtonColors(
            top: pick("colors.ribbon.top", "#FF8FC0"), mid: pick("colors.ribbon.mid", "#EE3F8C"),
            bottom: pick("colors.ribbon.bottom", "#D42877"), lip: pick("colors.ribbon.lip", "#8A1250"),
            text: Color.white
        )
    }
    /// colors.coach fill/text/lip, the tutorial bubble.
    var coachFill: Color { return pick("colors.coach.fill", "#FFF6E6") }
    var coachText: Color { return pick("colors.coach.text", "#3A1C78") }
    var coachLip: Color { return pick("colors.coach.lip", "#C9A7F0") }

    // MARK: Buttons
    /// colors.button.primary (gold = the way on), .violet (everything else), .teal (rewarded video only).
    func button(_ kind: BooButtonKind) -> BooButtonColors {
        switch kind {
        case .primary:
            return buttonColors("primary", "#FFE07A", "#FFBD35", "#FF9A1F", "#A84300", "#3D1A00")
        case .secondary, .plain:
            return buttonColors("violet", "#A98AFF", "#7A52EE", "#6238D6", "#371A93", "#FFFFFF")
        case .video:
            return buttonColors("teal", "#A6FFF0", "#40DCC6", "#1FB9A8", "#0A6A64", "#05332F")
        }
    }

    // MARK: Families, rooms, jars
    /// Family names in the order of GhostFamily (Board/GhostNode.swift): ember = 0 ... nox = 11.
    static let familyOrder: [String] = [
        "ember", "pip", "merlo", "fizz", "moss", "dot", "nap", "rex", "rosie", "cocoa", "patch", "nox"
    ]

    /// colors.ghosts.<name>: ember pip merlo fizz moss dot nap rex rosie cocoa patch nox asleep wisp.
    func ghost(_ name: String) -> Color {
        return theme.color(path: "colors.ghosts.\(name)") ?? Color(uiColor: Theme.parseColor("#C79BFF") ?? .white)
    }

    /// Family color by index (0 = ember ... 11 = nox).
    func ghost(index: Int) -> Color {
        let names = BooPalette.familyOrder
        guard index >= 0, index < names.count else { return ghost("wisp") }
        return ghost(names[index])
    }

    /// colors.shelves.<room>: three colors light to dark. Rooms: attic porch kitchen library cellar tower.
    func shelf(_ room: String) -> [Color] {
        return theme.colorList(path: "colors.shelves.\(room)")
    }

    /// colors.jarGlass.<skin>: two colors. Skins: classic honey rose mint silver gold opal.
    func jarGlass(_ skin: String) -> [Color] {
        return theme.colorList(path: "colors.jarGlass.\(skin)")
    }

    // MARK: Private
    private func pick(_ path: String, _ fallback: String) -> Color {
        if let found = theme.color(path: path) { return found }
        return Color(uiColor: Theme.parseColor(fallback) ?? .magenta)
    }

    private func buttonColors(
        _ name: String, _ top: String, _ mid: String, _ bottom: String, _ lip: String, _ text: String
    ) -> BooButtonColors {
        let base = "colors.button.\(name)"
        return BooButtonColors(
            top: pick("\(base).top", top), mid: pick("\(base).mid", mid), bottom: pick("\(base).bottom", bottom),
            lip: pick("\(base).lip", lip), text: pick("\(base).text", text)
        )
    }
}

/// The three button colors of the brand book.
enum BooButtonKind {
    /// Gold: the way on (Play, Next, Buy). One per screen or panel.
    case primary
    /// Violet: everything else.
    case secondary
    /// Teal: a rewarded video only, and the label says what you get.
    case video
    /// No fill: underlined soft text ("No thanks").
    case plain
}

/// Gradient (top, mid at 46-50%, bottom), the 6 pt lip under it, and the label color.
struct BooButtonColors {
    let top: Color
    let mid: Color
    let bottom: Color
    let lip: Color
    let text: Color

    var gradient: LinearGradient {
        return LinearGradient(
            stops: [
                Gradient.Stop(color: top, location: 0),
                Gradient.Stop(color: mid, location: 0.48),
                Gradient.Stop(color: bottom, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// Text styles of tokens.json "type". Display = DynaPuff 700, body = Baloo 2 500, bold = Baloo 2 700.
enum BooTextStyle {
    /// DynaPuff 34, family words.
    case word
    /// DynaPuff 28, the big Play button.
    case playButton
    /// DynaPuff 25, the pink ribbon on panels.
    case ribbon
    /// DynaPuff 24, screen titles.
    case title
    /// DynaPuff 21, buttons.
    case button
    /// DynaPuff 19, section headings.
    case heading
    /// DynaPuff 36, large numbers.
    case numberLarge
    /// Baloo 2 Medium 17.
    case body
    /// Baloo 2 Medium 14.
    case small
    /// Baloo 2 Medium 12.5.
    case legal
    /// Baloo 2 Bold 17.
    case bold
    /// Baloo 2 Bold 14.
    case boldSmall
}

extension Theme {
    /// Typed colors (see BooPalette).
    var palette: BooPalette {
        return BooPalette(theme: self)
    }

    /// The point size of a text style, from tokens.json "type".
    func booSize(_ style: BooTextStyle) -> CGFloat {
        let value: Double
        switch style {
        case .word: value = number("type.display.sizes.word") ?? 34
        case .playButton: value = number("type.display.sizes.playButton") ?? 28
        case .ribbon: value = number("type.display.sizes.ribbon") ?? 25
        case .title: value = number("type.display.sizes.title") ?? 24
        case .button: value = number("type.display.sizes.button") ?? 21
        case .heading: value = number("type.display.sizes.heading") ?? 19
        case .numberLarge: value = number("type.display.sizes.numberLarge") ?? 36
        case .body: value = number("type.body.size") ?? 17
        case .small: value = number("type.body.small") ?? 14
        case .legal: value = number("type.body.legal") ?? 12.5
        case .bold: value = number("type.bold.size") ?? 17
        case .boldSmall: value = number("type.bold.small") ?? 14
        }
        return CGFloat(value)
    }

    /// The font of a text style, for example `theme.booFont(.title)`. Pass `size` to override the token size.
    func booFont(_ style: BooTextStyle, size: CGFloat? = nil) -> Font {
        let points = size ?? booSize(style)
        switch style {
        case .word, .playButton, .ribbon, .title, .button, .heading, .numberLarge:
            return font(.display, size: points)
        case .body, .small, .legal:
            return font(.body, size: points)
        case .bold, .boldSmall:
            return font(.bodyBold, size: points)
        }
    }

    /// The UIKit/SpriteKit font name of a text style.
    func booFontName(_ style: BooTextStyle) -> String {
        switch style {
        case .word, .playButton, .ribbon, .title, .button, .heading, .numberLarge:
            return FontRegistry.display
        case .body, .small, .legal:
            return FontRegistry.body
        case .bold, .boldSmall:
            return FontRegistry.bodyBold
        }
    }

    /// tokens.json "radius": panel 34, card 24, button 24, buttonBig 28, buttonSmall 18, iconButton 18, tile 22.
    func radiusToken(_ name: String) -> CGFloat {
        let fallback: [String: Double] = [
            "panel": 34, "card": 24, "button": 24, "buttonBig": 28, "buttonSmall": 18, "iconButton": 18, "tile": 22
        ]
        return CGFloat(number("radius.\(name)") ?? fallback[name] ?? 24)
    }

    /// tokens.json "spacing": screen 14, panel 22, s 8, m 14, l 20.
    func spacingToken(_ name: String) -> CGFloat {
        let fallback: [String: Double] = ["screen": 14, "panel": 22, "s": 8, "m": 14, "l": 20]
        return CGFloat(number("spacing.\(name)") ?? fallback[name] ?? 14)
    }

    /// tokens.json "size": header 52, counter 38, boosters 92, boosterToBanner 14, banner 50, tabBar 62,
    /// iconButton 48, minTap 44, jarWidthMax 88, buttonLip 6.
    func sizeToken(_ name: String) -> CGFloat {
        let fallback: [String: Double] = [
            "header": 52, "counter": 38, "boosters": 92, "boosterToBanner": 14, "banner": 50, "tabBar": 62,
            "iconButton": 48, "minTap": 44, "jarWidthMax": 88, "buttonLip": 6
        ]
        return CGFloat(number("size.\(name)") ?? fallback[name] ?? 44)
    }

    /// tokens.json "timing" in SECONDS (the file has milliseconds): select, putDown, rise, fly, dive, gap, squash,
    /// melt, bigGhost, refused, undo, panel, star, starGap, coinCount, press, winDelay, stuckDelay.
    /// ("flyPerPoint" is not a time; read it with `number("timing.flyPerPoint")`.)
    func seconds(_ name: String) -> Double {
        let fallback: [String: Double] = [
            "select": 170, "putDown": 160, "rise": 120, "fly": 330, "dive": 130, "gap": 60, "squash": 700, "melt": 460,
            "bigGhost": 1150, "refused": 380, "undo": 260, "panel": 420, "star": 500, "starGap": 260,
            "coinCount": 700, "press": 80, "winDelay": 1750, "stuckDelay": 900
        ]
        return (number("timing.\(name)") ?? fallback[name] ?? 300) / 1000
    }
}
