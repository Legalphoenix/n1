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
    private let maxBackupFiles = 10
    private let backupPrefix = "appstate-"
    private(set) var lastLoadError: Error?

    private static let backupFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()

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

    private var directoryURL: URL {
        fileURL.deletingLastPathComponent()
    }

    func load() -> StoredAppState {
        guard let data = try? Data(contentsOf: fileURL) else {
            lastLoadError = nil
            return StoredAppState(words: [], config: .default, importBatches: [])
        }
        do {
            let decoded = try JSONDecoder().decode(StoredAppState.self, from: data)
            lastLoadError = nil
            return decoded
        } catch {
            // Fall back to empty state if decoding fails (basic migration safety)
            lastLoadError = error
            return StoredAppState(words: [], config: .default, importBatches: [])
        }
    }

    func save(words: [WordState], config: UserConfig, importBatches: [ImportBatchRecord]) {
        queue.async {
            do {
                let state = StoredAppState(words: words, config: config, importBatches: importBatches)
                let data = try JSONEncoder().encode(state)
                try data.write(to: self.fileURL, options: [.atomic])
                try self.writeBackup(data: data)
            } catch {
                print("[WordStore] Failed to persist state: \(error)")
            }
        }
    }

    func availableBackups() -> [URL] {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: [.creationDateKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) else {
            return []
        }
        return contents
            .filter { $0.lastPathComponent.hasPrefix(backupPrefix) }
            .sorted { lhs, rhs in
                let lhsValues = try? lhs.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
                let rhsValues = try? rhs.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
                let lhsDate = lhsValues?.creationDate ?? lhsValues?.contentModificationDate ?? .distantPast
                let rhsDate = rhsValues?.creationDate ?? rhsValues?.contentModificationDate ?? .distantPast
                return lhsDate > rhsDate
            }
    }

    func latestBackupURL() -> URL? {
        availableBackups().first
    }

    func restore(from backupURL: URL) throws -> StoredAppState {
        let data = try Data(contentsOf: backupURL)
        try data.write(to: fileURL, options: [.atomic])
        let decoded = try JSONDecoder().decode(StoredAppState.self, from: data)
        lastLoadError = nil
        return decoded
    }

    private func writeBackup(data: Data) throws {
        let timestamp = Self.backupFormatter.string(from: Date())
        let backupName = "\(backupPrefix)\(timestamp).json"
        let backupURL = directoryURL.appendingPathComponent(backupName)
        try data.write(to: backupURL, options: [.atomic])
        try pruneBackups()
    }

    private func pruneBackups() throws {
        let fm = FileManager.default
        let contents = try fm.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: [.creationDateKey, .contentModificationDateKey], options: [.skipsHiddenFiles])
        let backupFiles = contents.filter { $0.lastPathComponent.hasPrefix(backupPrefix) }
        guard backupFiles.count > maxBackupFiles else { return }

        let sorted = try backupFiles.map { url -> (URL, Date) in
            let values = try url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
            let date = values.creationDate ?? values.contentModificationDate ?? .distantPast
            return (url, date)
        }
        .sorted { $0.1 > $1.1 }

        for entry in sorted.suffix(from: maxBackupFiles) {
            try? fm.removeItem(at: entry.0)
        }
    }
}
