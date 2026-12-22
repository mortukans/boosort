import CoreGraphics
import CoreText
import Foundation

/// Registers every .ttf in the app and finds a font by its file name.
///
/// Why not the usual UIAppFonts list plus a font name in code: several files in shared/fonts carry surprising
/// internal names (fredoka-700.ttf is "FredokaLight-Bold", nunito-800.ttf is "NunitoExtraLight-ExtraBold").
/// Using the file name avoids guessing. For SpriteKit: `label.fontName = FontRegistry.postScriptName(file: "baloo-2-800")`.
enum FontRegistry {
    private static let names: [String: String] = registerAll()

    static func postScriptName(file: String) -> String? {
        return names[file]
    }

    private static func registerAll() -> [String: String] {
        var result: [String: String] = [:]
        var urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        urls += Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "fonts") ?? []
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            if let provider = CGDataProvider(url: url as CFURL),
               let font = CGFont(provider),
               let name = font.postScriptName as String? {
                result[url.deletingPathExtension().lastPathComponent] = name
            }
        }
        return result
    }
}
