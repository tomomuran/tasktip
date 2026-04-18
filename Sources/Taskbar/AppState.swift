import Combine
import Foundation
import UserNotifications

@MainActor
final class AppState: ObservableObject {
    private static let pomodoroTaskMenuLimit = 6

    @Published private(set) var projects: [ProjectPreset]
    @Published private(set) var tasks: [TaskItem]
    @Published var selectedProjectID: UUID?
    @Published private(set) var pomodoro: PomodoroState

    private let storage = LocalStore()
    private let pomodoroController: PomodoroController

    init() {
        let persisted = (try? storage.load()) ?? LocalStore.defaultState()
        projects = persisted.projects
        tasks = persisted.tasks
        selectedProjectID = persisted.selectedProjectID
        pomodoroController = PomodoroController(initialState: persisted.pomodoro)
        pomodoro = pomodoroController.currentState

        pomodoroController.onStateChange = { [weak self] state in
            guard let self else { return }
            pomodoro = state
            persist()
        }

        normalizeBootstrapState()
    }

    var selectedProjectName: String {
        guard let selectedProjectID,
              let project = projects.first(where: { $0.id == selectedProjectID }) else {
            return "すべて"
        }

        return project.name
    }

    var visibleTasks: [TaskItem] {
        let filtered = tasks.filter { task in
            guard let selectedProjectID else { return true }
            return task.projectID == selectedProjectID
        }

        return filtered.sorted(by: Self.sortTasks(lhs:rhs:))
    }

    var incompleteVisibleTasks: [TaskItem] {
        visibleTasks.filter { !$0.isCompleted }
    }

    var completedVisibleTasks: [TaskItem] {
        visibleTasks.filter(\.isCompleted)
    }

    var overdueCount: Int {
        incompleteVisibleTasks.filter {
            guard let dueDate = $0.dueDate else { return false }
            return Calendar.current.startOfDay(for: dueDate) < Calendar.current.startOfDay(for: Date())
        }.count
    }

    var activeTask: TaskItem? {
        guard let activeTaskID = pomodoro.activeTaskID else { return nil }
        return tasks.first(where: { $0.id == activeTaskID })
    }

    var activeTasks: [TaskItem] {
        tasks
            .filter { !$0.isCompleted && $0.isActive }
            .sorted(by: Self.sortTasks(lhs:rhs:))
    }

    var allIncompleteTasks: [TaskItem] {
        tasks
            .filter { !$0.isCompleted }
            .sorted(by: Self.sortTasks(lhs:rhs:))
    }

    var suggestedPomodoroTaskID: UUID? {
        activeTask?.id ?? incompleteVisibleTasks.first?.id ?? tasks.first(where: { !$0.isCompleted })?.id
    }

    var pomodoroCandidateTasks: [TaskItem] {
        Array(allIncompleteTasks.prefix(Self.pomodoroTaskMenuLimit))
    }

    var hasMorePomodoroCandidateTasks: Bool {
        allIncompleteTasks.count > Self.pomodoroTaskMenuLimit
    }

    var pomodoroCurrentTaskTitle: String {
        activeTask?.title ?? "対象タスクなし"
    }

    var pomodoroStatusTitle: String {
        switch (pomodoro.phase, pomodoro.isRunning) {
        case (.idle, _):
            return "待機中"
        case (_, true):
            return pomodoro.phase.title
        case (_, false):
            return "\(pomodoro.phase.title) 一時停止"
        }
    }

    var pomodoroStatusSummary: String {
        switch (pomodoro.phase, pomodoro.isRunning) {
        case (.idle, _):
            return "右クリックメニューか下の候補から開始できます"
        case (.focus, true):
            return "次は5分休憩に切り替わります"
        case (.breakPhase, true):
            return "休憩後は待機に戻ります"
        case (.focus, false), (.breakPhase, false):
            return "中断中です。再開するか別タスクで始め直せます"
        }
    }

    var canPausePomodoro: Bool {
        pomodoro.isRunning
    }

    var canResumePomodoro: Bool {
        !pomodoro.isRunning && pomodoro.phase != .idle
    }

    var canSkipPomodoroPhase: Bool {
        pomodoro.phase != .idle
    }

    var canResetPomodoro: Bool {
        pomodoro.phase != .idle || pomodoro.isRunning
    }

    func requestNotificationAuthorization() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func addTask(title: String, dueDate: Date?, projectID: UUID?) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        let task = TaskItem(
            id: UUID(),
            title: trimmedTitle,
            isCompleted: false,
            isActive: false,
            projectID: projectID,
            dueDate: dueDate,
            createdAt: Date(),
            completedAt: nil,
            sortOrder: tasks.count
        )

        tasks.append(task)
        persist()
    }

    func updateTaskTitle(_ taskID: UUID, title: String) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].title = title
        persist()
    }

    func task(for taskID: UUID) -> TaskItem? {
        tasks.first(where: { $0.id == taskID })
    }

    func toggleTaskCompletion(_ taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].isCompleted.toggle()
        tasks[index].completedAt = tasks[index].isCompleted ? Date() : nil
        if tasks[index].isCompleted {
            tasks[index].isActive = false
            if pomodoro.activeTaskID == taskID {
                pomodoroController.reset()
            }
        }
        persist()
    }

    func toggleTaskActive(_ taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        guard !tasks[index].isCompleted else { return }
        tasks[index].isActive.toggle()
        persist()
    }

    func deleteTask(_ taskID: UUID) {
        tasks.removeAll(where: { $0.id == taskID })

        if pomodoro.activeTaskID == taskID {
            pomodoroController.reset()
        } else {
            persist()
        }
    }

    func setTaskDueDate(_ taskID: UUID, dueDate: Date?) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].dueDate = dueDate
        persist()
    }

    func assignTask(_ taskID: UUID, to projectID: UUID?) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].projectID = projectID
        persist()
    }

    func addProject(name: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let project = ProjectPreset(
            id: UUID(),
            name: trimmedName,
            color: ProjectColorToken.nextColor(after: projects.count),
            sortOrder: projects.count
        )

        projects.append(project)
        selectedProjectID = project.id
        persist()
    }

    func renameProject(_ projectID: UUID, name: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              let index = projects.firstIndex(where: { $0.id == projectID }) else { return }

        projects[index].name = trimmedName
        persist()
    }

    func updateProjectColor(_ projectID: UUID, color: ProjectColorToken) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        projects[index].color = color
        persist()
    }

    func cycleProjectColor(_ projectID: UUID) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        let palette = ProjectColorToken.allCases
        guard let currentIndex = palette.firstIndex(of: projects[index].color) else { return }
        let nextIndex = palette.index(after: currentIndex)
        projects[index].color = nextIndex == palette.endIndex ? palette[0] : palette[nextIndex]
        persist()
    }

    func deleteProject(_ projectID: UUID) {
        projects.removeAll(where: { $0.id == projectID })
        tasks.indices.forEach { index in
            if tasks[index].projectID == projectID {
                tasks[index].projectID = nil
            }
        }

        if selectedProjectID == projectID {
            selectedProjectID = nil
        }

        persist()
    }

    func selectProject(_ projectID: UUID?) {
        selectedProjectID = projectID
        persist()
    }

    func startPomodoro(taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }),
              tasks[index].isCompleted == false else { return }

        tasks[index].isActive = true
        pomodoroController.startFocus(taskID: taskID)
    }

    func pausePomodoro() {
        pomodoroController.pause()
    }

    func resumePomodoro() {
        pomodoroController.resume()
    }

    func skipPomodoroPhase() {
        pomodoroController.skipPhase()
    }

    func handlePomodoroButton(for taskID: UUID) {
        guard let task = task(for: taskID), !task.isCompleted else { return }

        if pomodoro.activeTaskID == taskID, pomodoro.phase != .idle {
            if pomodoro.isRunning {
                pausePomodoro()
            } else {
                resumePomodoro()
            }
            return
        }

        startPomodoro(taskID: taskID)
    }

    func pomodoroButtonSymbol(for taskID: UUID) -> String {
        guard pomodoro.activeTaskID == taskID, pomodoro.phase != .idle else { return "timer" }
        return pomodoro.isRunning ? "pause.circle" : "play.circle"
    }

    func togglePomodoro(for taskID: UUID? = nil) {
        if let taskID {
            handlePomodoroButton(for: taskID)
            return
        }

        if canPausePomodoro {
            pausePomodoro()
            return
        }

        if canResumePomodoro {
            resumePomodoro()
            return
        }

        guard let preferredTaskID = suggestedPomodoroTaskID else { return }
        startPomodoro(taskID: preferredTaskID)
    }

    func resetPomodoro() {
        pomodoroController.reset()
    }

    private func normalizeBootstrapState() {
        if let selectedProjectID,
           projects.contains(where: { $0.id == selectedProjectID }) == false {
            self.selectedProjectID = nil
        }

        if let activeTaskID = pomodoro.activeTaskID,
           let task = task(for: activeTaskID),
           task.isCompleted == false {
            persist()
            return
        }

        if pomodoro.phase != .idle || pomodoro.activeTaskID != nil {
            pomodoroController.reset()
            return
        }

        persist()
    }

    private func persist() {
        let snapshot = PersistedAppState(
            projects: projects,
            tasks: tasks,
            selectedProjectID: selectedProjectID,
            pomodoro: pomodoroController.currentState
        )

        do {
            try storage.save(snapshot)
        } catch {
            NSLog("Failed to persist state: \(error.localizedDescription)")
        }
    }

    private static func sortTasks(lhs: TaskItem, rhs: TaskItem) -> Bool {
        if lhs.isCompleted != rhs.isCompleted {
            return rhs.isCompleted
        }

        switch (lhs.dueDate, rhs.dueDate) {
        case let (lhsDate?, rhsDate?) where lhsDate != rhsDate:
            return lhsDate < rhsDate
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        default:
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            return lhs.createdAt < rhs.createdAt
        }
    }
}
