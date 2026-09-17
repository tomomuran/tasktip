import Foundation
import Testing
@testable import Tasktip

struct LocalStoreTests {
    @Test func firstLaunchCreatesDefaultStateOnlyWhenBothFilesAreMissing() throws {
        let fixture = try StoreFixture()
        defer { fixture.remove() }

        let state = try fixture.store.load()

        #expect(state.tasks.isEmpty)
        #expect(state.projects.count == 1)
        #expect(state.selectedProjectID == state.projects.first?.id)
        #expect(!FileManager.default.fileExists(atPath: fixture.currentFile.path))
    }

    @Test func savedStateTakesPrecedenceOverLegacyData() throws {
        let fixture = try StoreFixture()
        defer { fixture.remove() }
        let current = LocalStore.defaultState()
        let legacy = LocalStore.defaultState()
        try fixture.store.save(current)
        try fixture.legacyStore.save(legacy)

        let loaded = try fixture.store.load()

        #expect(loaded.projects == current.projects)
        #expect(loaded.selectedProjectID == current.selectedProjectID)
    }

    @Test @MainActor func legacyDataMigratesWithoutChangingTheLegacyFile() throws {
        let fixture = try StoreFixture()
        defer { fixture.remove() }
        let legacy = LocalStore.defaultState()
        try fixture.legacyStore.save(legacy)
        let original = try Data(contentsOf: fixture.legacyFile)

        let appState = try AppState(storage: fixture.store)

        #expect(appState.projects == legacy.projects)
        #expect(try fixture.store.load().projects == legacy.projects)
        #expect(FileManager.default.fileExists(atPath: fixture.currentFile.path))
        #expect(try Data(contentsOf: fixture.legacyFile) == original)
    }

    @Test @MainActor func corruptCurrentDataIsPreservedEvenWhenLegacyDataIsValid() throws {
        let fixture = try StoreFixture()
        defer { fixture.remove() }
        try fixture.legacyStore.save(LocalStore.defaultState())
        let corrupt = Data("{\"tasks\": [".utf8)
        try fixture.write(corrupt, to: fixture.currentFile)

        #expect(throws: (any Error).self) {
            _ = try AppState(storage: fixture.store)
        }

        #expect(try Data(contentsOf: fixture.currentFile) == corrupt)
    }

    @Test @MainActor func corruptLegacyDataDoesNotCreateAnEmptyCurrentFile() throws {
        let fixture = try StoreFixture()
        defer { fixture.remove() }
        let corrupt = Data("not valid JSON".utf8)
        try fixture.write(corrupt, to: fixture.legacyFile)

        #expect(throws: (any Error).self) {
            _ = try AppState(storage: fixture.store)
        }

        #expect(try Data(contentsOf: fixture.legacyFile) == corrupt)
        #expect(!FileManager.default.fileExists(atPath: fixture.currentFile.path))
    }

    @Test @MainActor func missingRequiredFieldsDoNotGetReplacedWithDefaults() throws {
        let fixture = try StoreFixture()
        defer { fixture.remove() }
        // 正しいJSONでも、必須フィールドの欠落を初回起動として扱わない。
        let unsupported = Data("{\"tasks\": []}".utf8)
        try fixture.write(unsupported, to: fixture.currentFile)

        #expect(throws: (any Error).self) {
            _ = try AppState(storage: fixture.store)
        }

        #expect(try Data(contentsOf: fixture.currentFile) == unsupported)
    }

    @Test func unreadableCurrentPathIsNotTreatedAsFirstLaunch() throws {
        let fixture = try StoreFixture()
        defer { fixture.remove() }
        // state.jsonがディレクトリの場合は、未存在とは別の読込エラーになる。
        try FileManager.default.createDirectory(at: fixture.currentFile, withIntermediateDirectories: true)
        try fixture.legacyStore.save(LocalStore.defaultState())

        #expect(throws: (any Error).self) {
            _ = try fixture.store.load()
        }
    }
}

private struct StoreFixture {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("Tasktip-store-tests-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    var currentDirectory: URL { root.appendingPathComponent("current") }
    var legacyDirectory: URL { root.appendingPathComponent("legacy") }
    var currentFile: URL { currentDirectory.appendingPathComponent("state.json") }
    var legacyFile: URL { legacyDirectory.appendingPathComponent("state.json") }
    var store: LocalStore { LocalStore(directoryURL: currentDirectory, legacyDirectoryURL: legacyDirectory) }
    var legacyStore: LocalStore { LocalStore(directoryURL: legacyDirectory, legacyDirectoryURL: nil) }

    func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}
