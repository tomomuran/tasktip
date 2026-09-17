import Foundation

struct LocalStore {
    private let directoryURL: URL
    private let legacyDirectoryURL: URL?

    init(
        directoryURL: URL = LocalStore.applicationDirectory(named: "Tasktip"),
        legacyDirectoryURL: URL? = LocalStore.applicationDirectory(named: "Taskbar")
    ) {
        self.directoryURL = directoryURL
        self.legacyDirectoryURL = legacyDirectoryURL
    }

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
        directoryURL.appendingPathComponent("state.json")
    }

    private static func applicationDirectory(named name: String) -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent(name, isDirectory: true)
    }

    func load() throws -> PersistedAppState {
        if let state = try load(from: fileURL) {
            return state
        }

        if let legacyDirectoryURL,
           let state = try load(from: legacyDirectoryURL.appendingPathComponent("state.json")) {
            return state
        }

        // 初回起動だけ初期化する。読込・デコードの失敗は呼び出し元へ返す。
        return Self.defaultState()
    }

    private func load(from url: URL) throws -> PersistedAppState? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }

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
