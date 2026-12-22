import Foundation

enum LevelStoreError: Error {
    case fileMissing(String)
    case unreadable(String)
    case empty(String)
}

/// Loads levels.json into the game's own `Level` struct.
/// Accepts both shapes: `[ {...}, {...} ]` and `{ "levels": [ {...} ], ... }`.
struct LevelStore<Level: Decodable> {
    let levels: [Level]

    private struct Wrapper: Decodable {
        let levels: [Level]
    }

    init(levels: [Level]) {
        self.levels = levels
    }

    init(resource: String = "levels", bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: resource, withExtension: "json") else {
            throw LevelStoreError.fileMissing(resource)
        }
        try self.init(data: try Data(contentsOf: url), name: resource)
    }

    init(data: Data, name: String = "levels") throws {
        let decoder = JSONDecoder()
        let decoded: [Level]
        do {
            decoded = try decoder.decode(Wrapper.self, from: data).levels
        } catch let wrapperError {
            do {
                decoded = try decoder.decode([Level].self, from: data)
            } catch let arrayError {
                throw LevelStoreError.unreadable("\(name): as object: \(wrapperError); as list: \(arrayError)")
            }
        }
        guard !decoded.isEmpty else {
            throw LevelStoreError.empty(name)
        }
        levels = decoded
    }

    var count: Int { return levels.count }

    /// Levels are numbered from 1, as the player sees them.
    func level(number: Int) -> Level? {
        let index = number - 1
        guard levels.indices.contains(index) else { return nil }
        return levels[index]
    }
}
