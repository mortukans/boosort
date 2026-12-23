import CoreGraphics
import CoreText
import Foundation

/// Registers every .ttf in the app and finds a font by its file name.
///
/// Why not the usual UIAppFonts list plus a font name in code: several files in shared/fonts carry surprising
/// internal names (fredoka-700.ttf is "FredokaLight-Bold", nunito-800.ttf is "NunitoExtraLight-ExtraBold").
/// Using the file name avoids guessing. For SpriteKit: `label.fontName = FontRegistry.postScriptName(file: "baloo-2-800")`.
///
/// Boo Sort ships three files (Resources/fonts). Their PostScript names, read from the files' name tables
/// (name ID 6) on 22 December 2026:
///
///     dynapuff-700.ttf  -> "DynaPuff-Bold"    display: titles, buttons, numbers
///     baloo-2-500.ttf   -> "BooText-Medium"   body text
///     baloo-2-700.ttf   -> "BooText-Bold"     bold body text
///
/// R01 B-044: "Boo Text" is Baloo 2 with a line height of 1.25 instead of 1.6, as the design uses. Nothing else is
/// changed. The font license wants another name for a changed version.
///
/// `Theme.load()` calls `registerAtLaunch()`, and GameServices.init calls `Theme.load()`, so the fonts are
/// in place before the first screen draws. SpriteKit labels: `FontRegistry.display` / `.body` / `.bodyBold`.
enum FontRegistry {
    /// PostScript name of DynaPuff 700 (display font).
    static let display = "DynaPuff-Bold"
    /// PostScript name of Baloo 2 500 (body font).
    static var body: String { return postScriptName(file: "baloo-2-500") ?? "BooText-Medium" }
    /// PostScript name of Baloo 2 700 (bold body font).
    static var bodyBold: String { return postScriptName(file: "baloo-2-700") ?? "BooText-Bold" }

    /// File name (without .ttf) to PostScript name, as read from the files. Used when a file cannot be read at run time.
    static let knownNames: [String: String] = [
        "dynapuff-700": display,
        "baloo-2-500": "BooText-Medium",
        "baloo-2-700": "BooText-Bold"
    ]

    private static let names: [String: String] = registerAll()

    /// Registers every bundled .ttf once. Safe to call any number of times; returns how many fonts were found.
    @discardableResult
    static func registerAtLaunch() -> Int {
        return names.count
    }

    static func postScriptName(file: String) -> String? {
        if let found = names[file] { return found }
        return knownNames[file]
    }

    /// The Boo Sort font for a theme role: display = DynaPuff, body = Baloo 2 Medium, bodyBold = Baloo 2 Bold.
    static func postScriptName(role: ThemeFont) -> String? {
        switch role {
        case .display: return display
        case .body: return body
        case .bodyBold: return bodyBold
        }
    }

    private static func registerAll() -> [String: String] {
        var result: [String: String] = [:]
        var urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        urls += Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "fonts") ?? []
        for url in urls {
            let file = url.deletingPathExtension().lastPathComponent
            if result[file] != nil { continue }
            // Fails harmlessly when the font is already registered (for example through UIAppFonts).
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            if let provider = CGDataProvider(url: url as CFURL),
               let font = CGFont(provider),
               let cfName = font.postScriptName {
                result[file] = cfName as String
            }
        }
        return result
    }
}
