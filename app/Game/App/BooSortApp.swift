import SwiftUI

/// Replaces Template/App/GameApp.swift and ExampleBoard.swift. make-app.sh puts it in place.
@main
struct BooSortApp: App {
    @StateObject private var services = GameServices(
        mode: ProcessInfo.processInfo.arguments.contains("-preview") || BooShot.has("-testSave") ? .preview : .live,
        gameSounds: SoundName.booSort,
        saveFolder: BooShot.testSaveFolder()
    )

    var body: some Scene {
        WindowGroup {
            BooShell(services: services)
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .onAppear {
                    BooProgress.giveStartKit(to: services)
                    BooShot.fillTestSave(services)
                }
        }
    }
}

extension SoundName {
    /// The game's own events. The common ones (button, coin, win ...) are loaded by the kit.
    /// PORT: sounds.json lists variants such as ghost_swirl_1 to _4. Pick one at random, never the same twice in a row.
    static let booSort: [SoundName] = [
        "ghost_swirl", "giggle", "cork_pop", "whoosh_free", "candle_light", "snore", "boo_soft"
    ].map { SoundName($0) }
}
