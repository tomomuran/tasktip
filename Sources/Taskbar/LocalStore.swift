import Foundation

struct LocalStore {
    private let currentDirectoryName = "Tasktip"
    private let legacyDirectoryName = "Taskbar"

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private var fileURL: URL {
        directoryURL(named: currentDirectoryName)
            .appendingPathComponent("state.json")
    }

    private var legacyFileURL: URL {
        directoryURL(named: legacyDirectoryName)
            .appendingPathComponent("state.json")
    }

    private func directoryURL(named name: String) -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent(name, isDirectory: true)
    }

    func load() throws -> PersistedAppState {
        let fileManager = FileManager.default
        let resolvedURL: URL

        if fileManager.fileExists(atPath: fileURL.path) {
            resolvedURL = fileURL
        } else {
            resolvedURL = legacyFileURL
        }

        let data = try Data(contentsOf: resolvedURL)
        return try decoder.decode(PersistedAppState.self, from: data)
    }

    func save(_ state: PersistedAppState) throws {
        let directoryURL = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let data = try encoder.encode(state)
        try data.write(to: fileURL, options: .atomic)
    }

    static func defaultState() -> PersistedAppState {
        let inbox = ProjectPreset(
            id: UUID(),
            name: "Inbox",
            color: .blue,
            sortOrder: 0
        )

        return PersistedAppState(
            projects: [inbox],
            tasks: [],
            selectedProjectID: inbox.id,
            pomodoro: .idle
        )
    }
}
