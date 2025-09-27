import Foundation

struct StoredAppState: Codable {
    var words: [WordState]
    var config: UserConfig
    var importBatches: [ImportBatchRecord]

    init(words: [WordState], config: UserConfig, importBatches: [ImportBatchRecord] = []) {
        self.words = words
        self.config = config
        self.importBatches = importBatches
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.words = try container.decodeIfPresent([WordState].self, forKey: .words) ?? []
        self.config = try container.decodeIfPresent(UserConfig.self, forKey: .config) ?? .default
        self.importBatches = try container.decodeIfPresent([ImportBatchRecord].self, forKey: .importBatches) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case words
        case config
        case importBatches
    }
}

final class WordStore {
    static let shared = WordStore()
    private let fileURL: URL
    private let queue = DispatchQueue(label: "WordStoreQueue", qos: .background)

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let fm = FileManager.default
            let baseDir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.homeDirectoryForCurrentUser
            let directory = baseDir.appendingPathComponent("NPlusOneTutor", isDirectory: true)
            if !fm.fileExists(atPath: directory.path) {
                try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            self.fileURL = directory.appendingPathComponent("appstate.json", isDirectory: false)
        }
    }

    func load() -> StoredAppState {
        guard let data = try? Data(contentsOf: fileURL) else {
            return StoredAppState(words: [], config: .default, importBatches: [])
        }
        do {
            let decoded = try JSONDecoder().decode(StoredAppState.self, from: data)
            return decoded
        } catch {
            // Fall back to empty state if decoding fails (basic migration safety)
            return StoredAppState(words: [], config: .default, importBatches: [])
        }
    }

    func save(words: [WordState], config: UserConfig, importBatches: [ImportBatchRecord]) {
        queue.async {
            do {
                let state = StoredAppState(words: words, config: config, importBatches: importBatches)
                let data = try JSONEncoder().encode(state)
                try data.write(to: self.fileURL, options: [.atomic])
            } catch {
                print("[WordStore] Failed to persist state: \(error)")
            }
        }
    }
}
