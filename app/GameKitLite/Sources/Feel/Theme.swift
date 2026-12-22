import SwiftUI
import UIKit

/// The colors the shared screens need. Game screens can read any other token by its path.
enum ThemeColor: String, CaseIterable {
    case background, card, text, textSoft, accent, accentDark, onAccent, success, danger
}

enum ThemeFont: String, CaseIterable {
    case display, body, bodyBold
}

/// Reads tokens.json. The file may have any nesting: every value gets a dotted path, for example
/// `theme.uiColor(path: "colors.board.edge")` or `theme.number("spacing.m")`.
///
/// The shared screens read a small "kit" block, which the developer adds to the game's tokens.json:
///
///     "kit": {
///       "background": "#2A1B4A", "card": "#3B2A63", "text": "#FFFFFF", "textSoft": "#CFC3EA",
///       "accent": "#FFB02E", "accentDark": "#C97A00", "onAccent": "#3A2200",
///       "success": "#58D68D", "danger": "#FF6B6B",
///       "displayFont": "baloo-2-800", "bodyFont": "baloo-2-500", "bodyBoldFont": "baloo-2-700",
///       "radius": 20
///     }
///
/// Font values are the file names in shared/fonts without ".ttf". See FontRegistry for the reason.
struct Theme {
    private var colors: [String: UIColor] = [:]
    private var numbers: [String: Double] = [:]
    private var strings: [String: String] = [:]
    /// JSON arrays, for example "colors.shelves.attic". Every item is also stored as "path.0", "path.1" ...
    private var lists: [String: [String]] = [:]

    static let fallback = Theme(json: [:])

    init(json: [String: Any]) {
        collect(json, path: "")
    }

    static func load(resource: String = "tokens", bundle: Bundle = .main) -> Theme {
        // Theme.load() runs once in GameServices.init, so the fonts are registered before the first screen draws.
        FontRegistry.registerAtLaunch()
        guard let url = bundle.url(forResource: resource, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else {
            assertionFailure("tokens.json is missing or is not a JSON object")
            return Theme.fallback
        }
        return Theme(json: dictionary)
    }

    // MARK: Shared screens

    func color(_ role: ThemeColor) -> Color {
        return Color(uiColor: uiColor(role))
    }

    func uiColor(_ role: ThemeColor) -> UIColor {
        return colors["kit.\(role.rawValue)"] ?? Theme.defaultColor(role)
    }

    func font(_ role: ThemeFont, size: CGFloat) -> Font {
        if let file = strings["kit.\(role.rawValue)Font"], let name = FontRegistry.postScriptName(file: file) {
            return Font.custom(name, size: size)
        }
        if let name = FontRegistry.postScriptName(role: role) {
            return Font.custom(name, size: size)
        }
        return Font.system(size: size, weight: role == .body ? .medium : .heavy, design: .rounded)
    }

    var radius: CGFloat {
        return CGFloat(numbers["kit.radius"] ?? 20)
    }

    // MARK: Any token

    func uiColor(path: String) -> UIColor? {
        return colors[path]
    }

    func color(path: String) -> Color? {
        guard let found = colors[path] else { return nil }
        return Color(uiColor: found)
    }

    func number(_ path: String) -> Double? {
        return numbers[path]
    }

    func string(_ path: String) -> String? {
        return strings[path]
    }

    /// A JSON array of strings, for example `theme.stringList(path: "colors.shelves.attic")`.
    func stringList(path: String) -> [String]? {
        return lists[path]
    }

    /// A JSON array of colors, for example the three shelf colors of a room. Items that are not colors are skipped.
    func colorList(path: String) -> [Color] {
        guard let items = lists[path] else { return [] }
        var result: [Color] = []
        for item in items {
            if let found = Theme.parseColor(item) {
                result.append(Color(uiColor: found))
            }
        }
        return result
    }

    /// Every dotted path that holds a color, sorted. Handy for a debug screen.
    var allColorPaths: [String] {
        return colors.keys.sorted()
    }

    /// Every dotted path that holds a number, sorted.
    var allNumberPaths: [String] {
        return numbers.keys.sorted()
    }

    // MARK: Reading

    private mutating func collect(_ object: [String: Any], path: String) {
        for (key, value) in object {
            // {"accent": {"value": "#FFF"}} is stored as "accent".
            let isValueKey = !path.isEmpty && (key == "value" || key == "$value")
            let fullPath = isValueKey ? path : (path.isEmpty ? key : "\(path).\(key)")
            if let inner = value as? [String: Any] {
                collect(inner, path: fullPath)
            } else if let text = value as? String {
                strings[fullPath] = text
                if let color = Theme.parseColor(text) {
                    colors[fullPath] = color
                }
            } else if let number = value as? NSNumber {
                numbers[fullPath] = number.doubleValue
            } else if let items = value as? [Any] {
                var texts: [String] = []
                for (index, item) in items.enumerated() {
                    let itemPath = "\(fullPath).\(index)"
                    if let text = item as? String {
                        texts.append(text)
                        strings[itemPath] = text
                        if let color = Theme.parseColor(text) {
                            colors[itemPath] = color
                        }
                    } else if let number = item as? NSNumber {
                        texts.append(number.stringValue)
                        numbers[itemPath] = number.doubleValue
                    } else if let inner = item as? [String: Any] {
                        collect(inner, path: itemPath)
                    }
                }
                lists[fullPath] = texts
            }
        }
    }

    /// "#RGB", "#RRGGBB", "#RRGGBBAA", "rgb(r,g,b)" or "rgba(r,g,b,a)" (r, g, b from 0 to 255, a from 0 to 1).
    static func parseColor(_ text: String) -> UIColor? {
        if text.hasPrefix("rgb") {
            return parseRGBFunction(text)
        }
        guard text.hasPrefix("#") else { return nil }
        var hex = String(text.dropFirst())
        if hex.count == 3 {
            hex = hex.map { "\($0)\($0)" }.joined()
        }
        if hex.count == 6 {
            hex += "FF"
        }
        guard hex.count == 8, let value = UInt32(hex, radix: 16) else { return nil }
        return UIColor(
            red: CGFloat((value >> 24) & 0xFF) / 255,
            green: CGFloat((value >> 16) & 0xFF) / 255,
            blue: CGFloat((value >> 8) & 0xFF) / 255,
            alpha: CGFloat(value & 0xFF) / 255
        )
    }

    private static func parseRGBFunction(_ text: String) -> UIColor? {
        guard let open = text.firstIndex(of: "("), let close = text.lastIndex(of: ")"), open < close else { return nil }
        let inside = text[text.index(after: open)..<close]
        let parts: [String] = inside.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
        guard parts.count == 3 || parts.count == 4 else { return nil }
        var values: [Double] = []
        for part in parts {
            guard let value = Double(part) else { return nil }
            values.append(value)
        }
        let alpha: Double = values.count == 4 ? values[3] : 1
        return UIColor(
            red: CGFloat(values[0] / 255),
            green: CGFloat(values[1] / 255),
            blue: CGFloat(values[2] / 255),
            alpha: CGFloat(alpha)
        )
    }

    private static func defaultColor(_ role: ThemeColor) -> UIColor {
        switch role {
        case .background: return UIColor(red: 0.16, green: 0.11, blue: 0.29, alpha: 1)
        case .card: return UIColor(red: 0.24, green: 0.17, blue: 0.40, alpha: 1)
        case .text: return UIColor.white
        case .textSoft: return UIColor(red: 0.82, green: 0.77, blue: 0.93, alpha: 1)
        case .accent: return UIColor(red: 1.00, green: 0.69, blue: 0.18, alpha: 1)
        case .accentDark: return UIColor(red: 0.76, green: 0.45, blue: 0.00, alpha: 1)
        case .onAccent: return UIColor(red: 0.20, green: 0.12, blue: 0.00, alpha: 1)
        case .success: return UIColor(red: 0.35, green: 0.84, blue: 0.55, alpha: 1)
        case .danger: return UIColor(red: 1.00, green: 0.42, blue: 0.42, alpha: 1)
        }
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.fallback
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}
