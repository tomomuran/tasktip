import Foundation
import Testing
@testable import Tasktip

@Suite @MainActor
struct AppStateTests {
    @Test func undoResolvesDeletedProjectsAndPreservesArchivedProjects() throws {
        let activeProject = makeProject(name: "Active", sortOrder: 0)
        var archivedProject = makeProject(name: "Archived", sortOrder: 1)
        archivedProject.archivedAt = .now
        let activeTask = makeTask(title: "Active task", sortOrder: 0, projectID: activeProject.id)
        let archivedTask = makeTask(title: "Archived task", sortOrder: 1, projectID: archivedProject.id)
        let fixture = try StateFixture(projects: [activeProject, archivedProject], tasks: [activeTask, archivedTask])
        defer { fixture.cleanUp() }
        let appState = try AppState(storage: fixture.storage)

        appState.startPomodoro(taskID: activeTask.id)
        defer { appState.resetPomodoro() }
        appState.deleteTask(activeTask.id)
        let afterDeletion = try fixture.storage.load()
        #expect(!afterDeletion.tasks.contains { $0.id == activeTask.id })
        #expect(afterDeletion.pomodoro.phase == .idle)
        #expect(afterDeletion.pomodoro.activeTaskID == nil)
        appState.deleteProject(activeProject.id)
        appState.undoDeletion()

        let restoredTask = try #require(appState.task(for: activeTask.id))
        #expect(restoredTask.projectID == nil)
        #expect(appState.undoableDeletion == nil)
        #expect(try fixture.storage.load().tasks.first { $0.id == activeTask.id }?.projectID == nil)
        let reloaded = try AppState(storage: fixture.storage)
        #expect(reloaded.task(for: activeTask.id) != nil)
        #expect(reloaded.pomodoro.phase == .idle)
        #expect(reloaded.pomodoro.activeTaskID == nil)

        appState.deleteTask(archivedTask.id)
        appState.undoDeletion()

        #expect(appState.task(for: archivedTask.id)?.projectID == archivedProject.id)
        #expect(try fixture.storage.load().tasks.first { $0.id == archivedTask.id }?.projectID == archivedProject.id)
    }

    @Test func bootstrapRemovesDanglingReferencesAndInvalidTimer() throws {
        var archivedProject = makeProject(name: "Archived", sortOrder: 0)
        archivedProject.archivedAt = .now
        let orphan = makeTask(title: "Orphan", sortOrder: 0, projectID: UUID())
        let archivedTask = makeTask(title: "Archived task", sortOrder: 1, projectID: archivedProject.id)
        let fixture = try StateFixture(projects: [archivedProject], tasks: [orphan, archivedTask])
        defer { fixture.cleanUp() }
        var persisted = try fixture.storage.load()
        persisted.selectedProjectID = archivedProject.id
        persisted.pomodoro = PomodoroState(
            phase: .focus,
            isRunning: false,
            remainingSeconds: 120,
            endDate: nil,
            activeTaskID: UUID()
        )
        try fixture.storage.save(persisted)

        let appState = try AppState(storage: fixture.storage)

        #expect(appState.task(for: orphan.id)?.projectID == nil)
        #expect(appState.task(for: archivedTask.id)?.projectID == archivedProject.id)
        #expect(appState.selectedProjectID == nil)
        #expect(appState.pomodoro.phase == .idle)
        #expect(appState.pomodoro.activeTaskID == nil)
        let saved = try fixture.storage.load()
        #expect(saved.tasks.first { $0.id == orphan.id }?.projectID == nil)
        #expect(saved.tasks.first { $0.id == archivedTask.id }?.projectID == archivedProject.id)
        #expect(saved.selectedProjectID == nil)
        #expect(saved.pomodoro.phase == .idle)
    }

    @Test func newTasksStayAfterExistingTasksFollowingDeletionAndReload() throws {
        let tasks = (0..<4).map { makeTask(title: "Task \($0)", sortOrder: $0) }
        let fixture = try StateFixture(tasks: tasks)
        defer { fixture.cleanUp() }
        let appState = try AppState(storage: fixture.storage)

        appState.deleteTask(tasks[0].id)
        appState.deleteTask(tasks[1].id)
        #expect(appState.addTask(title: "New task", dueDate: nil, projectID: nil))
        #expect(appState.visibleTasks.map(\.title) == ["Task 2", "Task 3", "New task"])

        appState.undoDeletion()
        let reloaded = try AppState(storage: fixture.storage)
        #expect(reloaded.visibleTasks.map(\.title) == ["Task 1", "Task 2", "Task 3", "New task"])
        #expect(Set(reloaded.tasks.map(\.sortOrder)).count == reloaded.tasks.count)
    }

    @Test func newTaskOrderReservesThePendingUndoPosition() throws {
        let tasks = (0..<2).map { makeTask(title: "Task \($0)", sortOrder: $0) }
        let fixture = try StateFixture(tasks: tasks)
        defer { fixture.cleanUp() }
        let appState = try AppState(storage: fixture.storage)

        appState.deleteTask(tasks[1].id)
        #expect(appState.addTask(title: "New task", dueDate: nil, projectID: nil))
        appState.undoDeletion()

        #expect(appState.visibleTasks.map(\.title) == ["Task 0", "Task 1", "New task"])
        #expect(appState.visibleTasks.map(\.sortOrder) == [0, 1, 2])
        #expect(try fixture.storage.load().tasks.first { $0.title == "New task" }?.sortOrder == 2)
    }

    @Test func newProjectsStayAfterExistingProjectsFollowingDeletionAndReload() throws {
        let projects = (0..<4).map { makeProject(name: "Project \($0)", sortOrder: $0) }
        let fixture = try StateFixture(projects: projects)
        defer { fixture.cleanUp() }
        let appState = try AppState(storage: fixture.storage)

        appState.deleteProject(projects[0].id)
        appState.deleteProject(projects[1].id)
        appState.addProject(name: "New project")

        let reloaded = try AppState(storage: fixture.storage)
        #expect(reloaded.activeProjects.map(\.name) == ["Project 2", "Project 3", "New project"])
        #expect(reloaded.activeProjects.map(\.sortOrder) == [2, 3, 4])
    }

    @Test func runningCountdownDoesNotRequireSavingButStateChangesDo() {
        let running = PomodoroState(
            phase: .focus,
            isRunning: true,
            remainingSeconds: 1500,
            endDate: Date(timeIntervalSince1970: 2_000_000_000),
            activeTaskID: UUID()
        )
        var tick = running
        tick.remainingSeconds -= 1
        #expect(!AppState.shouldPersistPomodoroChange(from: running, to: tick))

        var paused = tick
        paused.isRunning = false
        paused.endDate = nil
        #expect(AppState.shouldPersistPomodoroChange(from: tick, to: paused))
        #expect(AppState.shouldPersistPomodoroChange(from: paused, to: running))

        var changedPause = paused
        changedPause.remainingSeconds -= 1
        #expect(AppState.shouldPersistPomodoroChange(from: paused, to: changedPause))

        var changedTask = running
        changedTask.activeTaskID = UUID()
        #expect(AppState.shouldPersistPomodoroChange(from: running, to: changedTask))

        var changedDeadline = running
        changedDeadline.endDate = running.endDate?.addingTimeInterval(10)
        #expect(AppState.shouldPersistPomodoroChange(from: running, to: changedDeadline))

        var changedPhase = running
        changedPhase.phase = .breakPhase
        #expect(AppState.shouldPersistPomodoroChange(from: running, to: changedPhase))
        #expect(AppState.shouldPersistPomodoroChange(from: running, to: .idle))
    }

    @Test func timerControlsPersistRestorableState() throws {
        let task = makeTask(title: "Focus", sortOrder: 0)
        let fixture = try StateFixture(tasks: [task])
        defer { fixture.cleanUp() }
        let appState = try AppState(storage: fixture.storage)
        defer { appState.resetPomodoro() }

        appState.startPomodoro(taskID: task.id)
        let started = try fixture.storage.load()
        #expect(started.pomodoro.phase == .focus)
        #expect(started.pomodoro.isRunning)
        #expect(started.pomodoro.endDate != nil)
        #expect(started.pomodoro.activeTaskID == task.id)
        #expect(started.tasks.first?.isActive == true)

        appState.pausePomodoro()
        let paused = try fixture.storage.load().pomodoro
        #expect(!paused.isRunning)
        #expect(paused.endDate == nil)
        #expect(paused.remainingSeconds == appState.pomodoro.remainingSeconds)

        appState.resumePomodoro()
        let resumed = try fixture.storage.load().pomodoro
        #expect(resumed.isRunning)
        #expect(resumed.endDate != nil)

        appState.skipPomodoroPhase()
        let skipped = try fixture.storage.load().pomodoro
        #expect(skipped.phase == .breakPhase)
        #expect(skipped.isRunning)
        #expect(skipped.endDate != nil)

        appState.resetPomodoro()
        let reset = try fixture.storage.load().pomodoro
        #expect(reset.phase == .idle)
        #expect(reset.activeTaskID == nil)
        #expect(!reset.isRunning)
    }

    @Test func countdownUpdatesTheDisplayWithoutRewritingTheSavedFile() async throws {
        let task = makeTask(title: "Focus", sortOrder: 0)
        let fixture = try StateFixture(tasks: [task])
        defer { fixture.cleanUp() }
        let appState = try AppState(storage: fixture.storage)
        defer { appState.resetPomodoro() }
        appState.startPomodoro(taskID: task.id)

        let file = fixture.directoryURL.appendingPathComponent("state.json")
        let savedData = try Data(contentsOf: file)
        let savedDate = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let initialSeconds = appState.pomodoro.remainingSeconds
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while appState.pomodoro.remainingSeconds == initialSeconds, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }

        #expect(appState.pomodoro.remainingSeconds < initialSeconds)
        #expect(try Data(contentsOf: file) == savedData)
        #expect(try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == savedDate)

        let persisted = try fixture.storage.load().pomodoro
        let restored = PomodoroController.reconcile(persisted)
        #expect(restored.phase == .focus)
        #expect(restored.remainingSeconds < initialSeconds)
    }
}

@Suite @MainActor
struct AppStateImprovementTests {
    @Test func saveFailureIsReportedAndClearedByNextSuccessfulSave() throws {
        let fixture = try StateFixture()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fixture.directoryURL.path)
            fixture.cleanUp()
        }
        let appState = try AppState(storage: fixture.storage)
        #expect(appState.saveFailureMessage == nil)

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: fixture.directoryURL.path)
        appState.addTask(title: "書けない", dueDate: nil, projectID: nil)
        #expect(appState.saveFailureMessage != nil)

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fixture.directoryURL.path)
        appState.addTask(title: "書ける", dueDate: nil, projectID: nil)
        #expect(appState.saveFailureMessage == nil)
        // 失敗した回の変更も、次の保存でまとめて書き出される
        #expect(try fixture.storage.load().tasks.map(\.title).sorted() == ["書けない", "書ける"].sorted())
    }

    @Test func titleUpdateTrimsAndRejectsBlank() throws {
        let task = makeTask(title: "元の名前", sortOrder: 0)
        let fixture = try StateFixture(tasks: [task])
        defer { fixture.cleanUp() }
        let appState = try AppState(storage: fixture.storage)

        for blank in ["", "   ", "\n"] {
            appState.updateTaskTitle(task.id, title: blank)
            #expect(appState.task(for: task.id)?.title == "元の名前")
        }

        appState.updateTaskTitle(task.id, title: "  新しい名前 ")
        #expect(appState.task(for: task.id)?.title == "新しい名前")
        #expect(try fixture.storage.load().tasks.first?.title == "新しい名前")
    }

    @Test func newProjectGetsLeastUsedActiveColor() throws {
        var archived = makeProject(name: "Archived", sortOrder: 1)
        archived.color = .green
        archived.archivedAt = .now
        let fixture = try StateFixture(projects: [makeProject(name: "Blue", sortOrder: 0), archived])
        defer { fixture.cleanUp() }
        let appState = try AppState(storage: fixture.storage)

        // アーカイブ済みの色は空きとして扱う
        appState.addProject(name: "次")
        #expect(appState.projects.last?.color == .green)

        let used: [ProjectColorToken] = ProjectColorToken.allCases.filter { $0 != .indigo }
        #expect(ProjectColorToken.leastUsed(in: used) == .indigo)
    }

    @Test func dueLabelsFollowReferenceDate() throws {
        let calendar = Calendar.current
        let reference = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12)))
        let nextDay = try #require(calendar.date(byAdding: .day, value: 1, to: reference))
        let previousDay = try #require(calendar.date(byAdding: .day, value: -1, to: reference))
        var task = makeTask(title: "期限", sortOrder: 0)

        task.dueDate = reference
        #expect(task.dueDateLabel(referenceDate: reference) == "今日")
        #expect(task.dueUrgency(referenceDate: reference) == .dueToday)

        task.dueDate = nextDay
        #expect(task.dueDateLabel(referenceDate: reference) == "明日")
        #expect(task.dueUrgency(referenceDate: reference) == .none)
        // 日付をまたいだ後は、同じ期限が「今日」になる
        #expect(task.dueDateLabel(referenceDate: nextDay) == "今日")

        task.dueDate = previousDay
        #expect(task.dueUrgency(referenceDate: reference) == .overdue)
    }
}

private struct StateFixture {
    let storage: LocalStore
    let directoryURL: URL

    init(projects: [ProjectPreset] = [], tasks: [TaskItem] = []) throws {
        directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("Tasktip-AppStateTests-\(UUID().uuidString)", isDirectory: true)
        storage = LocalStore(directoryURL: directoryURL, legacyDirectoryURL: nil)
        try storage.save(PersistedAppState(projects: projects, tasks: tasks, selectedProjectID: nil, pomodoro: .idle))
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: directoryURL)
    }
}

private func makeProject(name: String, sortOrder: Int) -> ProjectPreset {
    ProjectPreset(id: UUID(), name: name, color: .blue, sortOrder: sortOrder)
}

private func makeTask(title: String, sortOrder: Int, projectID: UUID? = nil) -> TaskItem {
    TaskItem(
        id: UUID(),
        title: title,
        isCompleted: false,
        isActive: false,
        projectID: projectID,
        dueDate: nil,
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        completedAt: nil,
        sortOrder: sortOrder
    )
}
