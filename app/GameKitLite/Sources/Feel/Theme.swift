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

    static let fallback = Theme(json: [:])

    init(json: [String: Any]) {
        collect(json, path: "")
    }

    static func load(resource: String = "tokens", bundle: Bundle = .main) -> Theme {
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
            }
        }
    }

    /// "#RGB", "#RRGGBB" or "#RRGGBBAA".
    static func parseColor(_ text: String) -> UIColor? {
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
