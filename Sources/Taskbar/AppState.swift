import AppKit
import Combine
import Foundation
import UserNotifications

// 削除した直後だけ復元できる控え。永続化はしない（削除自体は保存済み）
struct UndoableDeletion: Equatable {
    let id: UUID
    let tasks: [TaskItem]
}

@MainActor
final class AppState: ObservableObject {
    private static let pomodoroTaskMenuLimit = 6
    // 完了リストで既定表示する期間。今日を含む7日間
    private static let recentCompletionDays = 7
    private static let undoWindowSeconds: Double = 8

    @Published private(set) var projects: [ProjectPreset]
    @Published private(set) var tasks: [TaskItem]
    @Published var selectedProjectID: UUID?
    @Published private(set) var pomodoro: PomodoroState
    @Published private(set) var undoableDeletion: UndoableDeletion?
    // 保存は毎回全体を書き出すため、次の保存が成功すれば失敗分も取り戻せる
    @Published private(set) var saveFailureMessage: String?

    private let storage: LocalStore
    private let pomodoroController: PomodoroController
    private var undoExpiryTask: Task<Void, Never>?
    private var dayChangeObservation: AnyCancellable?

    init(storage: LocalStore = LocalStore()) throws {
        let persisted = try storage.load()
        self.storage = storage
        projects = persisted.projects
        tasks = persisted.tasks
        selectedProjectID = persisted.selectedProjectID
        pomodoroController = PomodoroController(initialState: persisted.pomodoro)
        pomodoro = pomodoroController.currentState

        pomodoroController.onStateChange = { [weak self] state in
            guard let self else { return }
            let needsSave = Self.shouldPersistPomodoroChange(from: pomodoro, to: state)
            pomodoro = state
            if needsSave {
                persist()
            }
        }

        normalizeBootstrapState()
        observeDayChanges()
    }

    // 「今日」「期限超過」などは描画時に計算するため、日付が変わったら描き直させる
    private func observeDayChanges() {
        dayChangeObservation = Publishers.Merge(
            NotificationCenter.default.publisher(for: .NSCalendarDayChanged),
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in
            MainActor.assumeIsolated {
                self?.objectWillChange.send()
            }
        }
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

    // 完了リストは既定で直近7日分だけを見せる。それ以前は件数だけ示して隠す。
    // 並びは完了した順（新しいものが上）。完了日時のないレガシーデータは最近側へ寄せる
    var recentCompletedVisibleTasks: [TaskItem] {
        let cutoff = Self.recentCompletionCutoff()
        return completedVisibleTasks
            .filter { task in
                guard let completedAt = task.completedAt else { return true }
                return completedAt >= cutoff
            }
            .sorted(by: Self.sortCompletedTasks(lhs:rhs:))
    }

    var olderCompletedVisibleTasks: [TaskItem] {
        let cutoff = Self.recentCompletionCutoff()
        return completedVisibleTasks
            .filter { task in
                guard let completedAt = task.completedAt else { return false }
                return completedAt < cutoff
            }
            .sorted(by: Self.sortCompletedTasks(lhs:rhs:))
    }

    var completedTodayVisibleCount: Int {
        let calendar = Calendar.current
        return completedVisibleTasks.filter { task in
            guard task.isCompleted, let completedAt = task.completedAt else { return false }
            return calendar.isDateInToday(completedAt)
        }.count
    }

    private static func recentCompletionCutoff(referenceDate: Date = .now) -> Date {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: referenceDate)
        return calendar.date(byAdding: .day, value: -(recentCompletionDays - 1), to: startOfToday) ?? startOfToday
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

    var activeProjects: [ProjectPreset] {
        projects.filter { !$0.isArchived }.sorted { $0.sortOrder < $1.sortOrder }
    }

    var archivedProjects: [ProjectPreset] {
        projects.filter(\.isArchived).sorted { lhs, rhs in
            let lhsDate = lhs.archivedAt ?? .distantPast
            let rhsDate = rhs.archivedAt ?? .distantPast
            // ISO8601保存は秒精度のため同時刻がありうる。sortOrderで決定的にする
            if lhsDate != rhsDate {
                return lhsDate > rhsDate
            }
            return lhs.sortOrder < rhs.sortOrder
        }
    }

    var archivedIncompleteCount: Int {
        let archivedIDs = Set(projects.filter(\.isArchived).map(\.id))
        guard !archivedIDs.isEmpty else { return 0 }
        return tasks.filter { task in
            guard task.isCompleted == false, let projectID = task.projectID else { return false }
            return archivedIDs.contains(projectID)
        }.count
    }

    // クイック追加のチップ用。最近タスクを追加・完了したプロジェクトが先頭に来る
    var quickAddProjects: [ProjectPreset] {
        let activity = lastActivityByProject
        return projects.filter { !$0.isArchived }.sorted { lhs, rhs in
            switch (activity[lhs.id], activity[rhs.id]) {
            case let (lhsDate?, rhsDate?) where lhsDate != rhsDate:
                return lhsDate > rhsDate
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                return lhs.sortOrder < rhs.sortOrder
            }
        }
    }

    private var lastActivityByProject: [UUID: Date] {
        var result: [UUID: Date] = [:]
        for task in tasks {
            guard let projectID = task.projectID else { continue }
            let activity = task.completedAt ?? task.createdAt
            if let known = result[projectID], known >= activity { continue }
            result[projectID] = activity
        }
        return result
    }

    func requestNotificationAuthorization() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    @discardableResult
    func addTask(title: String, dueDate: Date?, projectID: UUID?) -> Bool {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return false }

        let task = TaskItem(
            id: UUID(),
            title: trimmedTitle,
            isCompleted: false,
            isActive: true,
            projectID: resolveProjectID(projectID),
            dueDate: dueDate,
            createdAt: Date(),
            completedAt: nil,
            sortOrder: max(
                tasks.map(\.sortOrder).max() ?? -1,
                undoableDeletion?.tasks.map(\.sortOrder).max() ?? -1
            ) + 1
        )

        tasks.append(task)
        persist()
        return true
    }

    func updateTaskTitle(_ taskID: UUID, title: String) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty,
              let index = tasks.firstIndex(where: { $0.id == taskID }),
              tasks[index].title != trimmedTitle else { return }
        tasks[index].title = trimmedTitle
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
        guard let removed = task(for: taskID) else { return }
        tasks.removeAll(where: { $0.id == taskID })
        registerUndo([removed])

        if pomodoro.activeTaskID == taskID {
            // タイマーは復元対象に含めない。戻るのはタスクだけ
            pomodoroController.reset()
        } else {
            persist()
        }
    }

    // 表示中（フィルタ内）の完了タスクだけを消す。見えていないものは対象にしない
    func deleteCompletedVisibleTasks() {
        let removed = completedVisibleTasks
        guard !removed.isEmpty else { return }

        // 完了時に activeTaskID は必ず解除されるため、ここでタイマーの対象を消すことはない
        let removedIDs = Set(removed.map(\.id))
        tasks.removeAll { removedIDs.contains($0.id) }
        registerUndo(removed)
        persist()
    }

    func undoDeletion() {
        guard let deletion = undoableDeletion else { return }

        let existingIDs = Set(tasks.map(\.id))
        let restoredTasks = deletion.tasks.filter { !existingIDs.contains($0.id) }.map { task in
            var restoredTask = task
            restoredTask.projectID = resolveProjectID(task.projectID)
            return restoredTask
        }
        tasks.append(contentsOf: restoredTasks)
        clearUndo()
        persist()
    }

    func clearUndo() {
        undoExpiryTask?.cancel()
        undoExpiryTask = nil
        undoableDeletion = nil
    }

    private func registerUndo(_ removed: [TaskItem]) {
        // 直前の控えは上書きする。戻せるのは常に最後の削除だけ
        let deletion = UndoableDeletion(id: UUID(), tasks: removed)
        undoExpiryTask?.cancel()
        undoableDeletion = deletion

        undoExpiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.undoWindowSeconds))
            guard !Task.isCancelled else { return }
            self?.expireUndo(deletion.id)
        }
    }

    private func expireUndo(_ deletionID: UUID) {
        guard undoableDeletion?.id == deletionID else { return }
        undoableDeletion = nil
        undoExpiryTask = nil
    }

    func setTaskDueDate(_ taskID: UUID, dueDate: Date?) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].dueDate = dueDate
        persist()
    }

    func assignTask(_ taskID: UUID, to projectID: UUID?) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].projectID = resolveProjectID(projectID)
        persist()
    }

    // 削除済みIDの混入をモデル入口で遮断する。アーカイブ済みは割当先として合法
    private func resolveProjectID(_ projectID: UUID?) -> UUID? {
        projectID.flatMap { id in
            projects.contains(where: { $0.id == id }) ? id : nil
        }
    }

    func addProject(name: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let project = ProjectPreset(
            id: UUID(),
            name: trimmedName,
            color: ProjectColorToken.leastUsed(in: projects.filter { !$0.isArchived }.map(\.color)),
            sortOrder: (projects.map(\.sortOrder).max() ?? -1) + 1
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

    func archiveProject(_ projectID: UUID) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        projects[index].archivedAt = Date()

        if selectedProjectID == projectID {
            selectedProjectID = nil
        }

        persist()
    }

    func restoreProject(_ projectID: UUID) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        projects[index].archivedAt = nil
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
        // フィルタはアーカイブ済み・非実在プロジェクトを選択状態にしない
        if let projectID {
            guard projects.contains(where: { $0.id == projectID && !$0.isArchived }) else { return }
        }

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
        for index in tasks.indices {
            tasks[index].projectID = resolveProjectID(tasks[index].projectID)
        }

        if let selectedProjectID,
           projects.contains(where: { $0.id == selectedProjectID && !$0.isArchived }) == false {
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

    // 動作中の残り秒数は endDate から復元できるため、毎秒の表示更新では保存しない。
    static func shouldPersistPomodoroChange(from previous: PomodoroState, to next: PomodoroState) -> Bool {
        previous.phase != next.phase
            || previous.isRunning != next.isRunning
            || previous.endDate != next.endDate
            || previous.activeTaskID != next.activeTaskID
            || (!next.isRunning && previous.remainingSeconds != next.remainingSeconds)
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
            if saveFailureMessage != nil {
                saveFailureMessage = nil
            }
        } catch {
            NSLog("Failed to persist state: \(error.localizedDescription)")
            saveFailureMessage = error.localizedDescription
        }
    }

    // 完了済みは完了した順で並べる。同時刻は sortOrder と createdAt で決定的にする
    private static func sortCompletedTasks(lhs: TaskItem, rhs: TaskItem) -> Bool {
        switch (lhs.completedAt, rhs.completedAt) {
        case let (lhsDate?, rhsDate?) where lhsDate != rhsDate:
            return lhsDate > rhsDate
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
