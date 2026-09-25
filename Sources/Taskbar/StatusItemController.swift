import AppKit
import Combine
import SwiftUI

// ポップオーバーの開閉などビュー層だけが関心を持つ状態。ドメインモデルのAppStateには置かない
@MainActor
final class PopoverUIState: ObservableObject {
    @Published var isPopoverOpen = false
    @Published var hotKeyName = GlobalHotKey.Shortcut.optionSpace.displayName
    @Published var isHotKeyRegistered = false
    // 終了は入力欄のフォーカスを外さずに進むため、未確定の下書きをここに控えて終了時に確定させる
    var pendingTitleEdit: (taskID: UUID, title: String)?
}

@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let appState: AppState
    private let popoverUIState = PopoverUIState()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var cancellables = Set<AnyCancellable>()
    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?
    private var hotKey: GlobalHotKey?

    init(appState: AppState) {
        self.appState = appState
        super.init()
        configure()
        bindState()
        installHotKey()
    }

    func commitPendingEdits() {
        guard let edit = popoverUIState.pendingTitleEdit else { return }
        popoverUIState.pendingTitleEdit = nil
        appState.updateTaskTitle(edit.taskID, title: edit.title)
    }

    private func installHotKey() {
        let hotKey = GlobalHotKey { [weak self] in
            self?.togglePopover()
        }

        self.hotKey = hotKey
        popoverUIState.hotKeyName = hotKey.shortcut.displayName
        popoverUIState.isHotKeyRegistered = hotKey.isRegistered
    }

    private func configure() {
        if let button = statusItem.button {
            button.image = nil
            button.target = self
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        popover.delegate = self
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: Theme.popoverContentSize.width, height: Theme.popoverContentSize.height)
        popover.contentViewController = NSHostingController(
            rootView: PopoverRootView(
                onClose: { [weak self] in self?.popover.performClose(nil) },
                onQuit: { [weak self] in self?.terminate() }
            )
            .environmentObject(appState)
            .environmentObject(popoverUIState)
        )

        updateStatusTitle()
    }

    private func bindState() {
        appState.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.updateStatusTitle()
                }
            }
            .store(in: &cancellables)
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)

        if isRightClick {
            showControlMenu()
        } else {
            togglePopover()
        }
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }

        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            installOutsideClickMonitors()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc private func terminate() {
        NSApp.terminate(nil)
    }

    @objc private func pausePomodoroFromMenu() {
        appState.pausePomodoro()
    }

    @objc private func resumePomodoroFromMenu() {
        appState.resumePomodoro()
    }

    @objc private func skipPomodoroPhaseFromMenu() {
        appState.skipPomodoroPhase()
    }

    @objc private func resetPomodoroFromMenu() {
        appState.resetPomodoro()
    }

    @objc private func startPomodoroFromMenu(_ sender: NSMenuItem) {
        guard let rawTaskID = sender.representedObject as? String,
              let taskID = UUID(uuidString: rawTaskID) else { return }

        appState.startPomodoro(taskID: taskID)
    }

    @objc private func openPopoverFromMenu() {
        togglePopover()
    }

    private func updateStatusTitle() {
        guard let button = statusItem.button else { return }
        button.attributedTitle = menuBarTitle()
        button.toolTip = menuBarTooltip()
    }

    private func showControlMenu() {
        if popover.isShown {
            popover.performClose(nil)
        }

        statusItem.menu = makeControlMenu()
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    func popoverDidShow(_ notification: Notification) {
        popoverUIState.isPopoverOpen = true
    }

    func popoverDidClose(_ notification: Notification) {
        popoverUIState.isPopoverOpen = false
        // 取り消しは開いている間だけの猶予。閉じた時点で削除を確定させる
        appState.clearUndo()
        removeOutsideClickMonitors()
    }

    private func installOutsideClickMonitors() {
        removeOutsideClickMonitors()

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return event }
            self.handleOutsideClick(at: event.locationInWindow, in: event.window)
            return event
        }

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.handleOutsideClick(atScreenPoint: event.locationInWindow)
        }
    }

    private func removeOutsideClickMonitors() {
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }

        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
    }

    private func handleOutsideClick(at locationInWindow: NSPoint, in window: NSWindow?) {
        guard popover.isShown else { return }

        // ローカルモニタに届くクリックは自アプリのウィンドウ宛のみ。
        // accessoryアプリの自ウィンドウはポップオーバー本体・シート・メニュー・
        // DatePickerのカレンダー等の補助ウィンドウに限られるため、すべて内側扱いにする。
        // 外側（他アプリやデスクトップ）のクリックはグローバルモニタ側が閉じる。
        guard window == nil else { return }

        popover.performClose(nil)
    }

    private func handleOutsideClick(atScreenPoint screenPoint: NSPoint) {
        guard popover.isShown else { return }

        if isStatusItemClick(screenPoint: screenPoint) || isPopoverClick(screenPoint: screenPoint) {
            return
        }

        popover.performClose(nil)
    }

    private func isStatusItemClick(screenPoint: NSPoint) -> Bool {
        guard let button = statusItem.button,
              let buttonWindow = button.window else {
            return false
        }

        let buttonRectInWindow = button.convert(button.bounds, to: nil)
        let buttonRectOnScreen = buttonWindow.convertToScreen(buttonRectInWindow)
        return buttonRectOnScreen.contains(screenPoint)
    }

    private func isPopoverClick(screenPoint: NSPoint) -> Bool {
        guard let popoverWindow = popover.contentViewController?.view.window else {
            return false
        }

        if popoverWindow.frame.contains(screenPoint) {
            return true
        }

        return attachedSheets(of: popoverWindow).contains { $0.frame.contains(screenPoint) }
    }

    private func attachedSheets(of root: NSWindow) -> [NSWindow] {
        var result: [NSWindow] = []
        var queue: [NSWindow] = root.sheets
        while let next = queue.first {
            queue.removeFirst()
            result.append(next)
            queue.append(contentsOf: next.sheets)
        }
        return result
    }

    private func makeControlMenu() -> NSMenu {
        let menu = NSMenu()

        let statusItem = NSMenuItem(title: appState.pomodoroStatusTitle + " " + appState.pomodoro.remainingSeconds.mmssString, action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        menu.addItem(statusItem)

        let taskItem = NSMenuItem(title: appState.pomodoroCurrentTaskTitle, action: nil, keyEquivalent: "")
        taskItem.isEnabled = false
        menu.addItem(taskItem)

        let summaryItem = NSMenuItem(title: appState.pomodoroStatusSummary, action: nil, keyEquivalent: "")
        summaryItem.isEnabled = false
        menu.addItem(summaryItem)
        menu.addItem(.separator())

        if appState.canPausePomodoro {
            menu.addItem(menuItem(title: "一時停止", action: #selector(pausePomodoroFromMenu)))
        }

        if appState.canResumePomodoro {
            menu.addItem(menuItem(title: "再開", action: #selector(resumePomodoroFromMenu)))
        }

        if appState.canSkipPomodoroPhase {
            menu.addItem(menuItem(title: "スキップ", action: #selector(skipPomodoroPhaseFromMenu)))
        }

        if appState.canResetPomodoro {
            menu.addItem(menuItem(title: "リセット", action: #selector(resetPomodoroFromMenu)))
        }

        if !appState.pomodoroCandidateTasks.isEmpty {
            let taskMenuTitle = appState.pomodoro.phase == .idle ? "タスクを選んで開始" : "別タスクで開始"
            let taskMenuItem = NSMenuItem(title: taskMenuTitle, action: nil, keyEquivalent: "")
            let taskMenu = NSMenu(title: taskMenuTitle)

            for task in appState.pomodoroCandidateTasks {
                let item = NSMenuItem(title: menuTitle(for: task), action: #selector(startPomodoroFromMenu(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = task.id.uuidString
                taskMenu.addItem(item)
            }

            if appState.hasMorePomodoroCandidateTasks {
                taskMenu.addItem(.separator())
                taskMenu.addItem(menuItem(title: "続きは Tasktip を開く", action: #selector(openPopoverFromMenu)))
            }

            taskMenuItem.submenu = taskMenu
            menu.addItem(taskMenuItem)
        } else {
            let noTaskItem = NSMenuItem(title: "開始できる未完了タスクがありません", action: nil, keyEquivalent: "")
            noTaskItem.isEnabled = false
            menu.addItem(noTaskItem)
        }

        menu.addItem(.separator())
        menu.addItem(menuItem(title: "Tasktip を開く", action: #selector(openPopoverFromMenu)))
        menu.addItem(menuItem(title: "終了", action: #selector(terminate)))

        return menu
    }

    private func menuBarTitle() -> NSAttributedString {
        let textAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.labelColor,
        ]

        let title = NSMutableAttributedString()

        if appState.saveFailureMessage != nil {
            title.append(
                NSAttributedString(
                    string: "⚠︎ 未保存",
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                        .foregroundColor: NSColor.systemRed,
                    ]
                )
            )
        }

        if let timerSegment = pomodoroSegment() {
            if title.length > 0 {
                title.append(NSAttributedString(string: "  ", attributes: textAttributes))
            }
            title.append(timerSegment)
        }

        let (tasks, overflow) = menuBarTasks()

        for task in tasks {
            if title.length > 0 {
                title.append(NSAttributedString(string: "  ", attributes: textAttributes))
            }

            let dotColor = projectColor(for: task.projectID) ?? .systemGray
            title.append(
                NSAttributedString(
                    string: "●",
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 12, weight: .bold),
                        .foregroundColor: dotColor,
                    ]
                )
            )
            title.append(
                NSAttributedString(
                    string: " \(task.title.ellipsized(maxCharacters: 7))",
                    attributes: textAttributes
                )
            )
        }

        if overflow > 0 {
            title.append(
                NSAttributedString(
                    string: title.length > 0 ? "  +\(overflow)" : "+\(overflow)",
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                        .foregroundColor: NSColor.secondaryLabelColor,
                    ]
                )
            )
        }

        guard title.length > 0 else {
            return NSAttributedString(
                string: "Tasktip",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                    .foregroundColor: NSColor.labelColor,
                ]
            )
        }

        return title
    }

    // タイマー動作中はポップオーバーを開かなくても残り時間が読めるようにする。
    // 動作中は塗りつぶし、一時停止中は中空のドットで区別する
    private func pomodoroSegment() -> NSAttributedString? {
        guard appState.pomodoro.phase != .idle else { return nil }

        let isRunning = appState.pomodoro.isRunning
        let phaseColor = appState.pomodoro.phase == .focus ? Theme.accentNSColor : Theme.breakNSColor
        let segment = NSMutableAttributedString(
            string: isRunning ? "●" : "○",
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .bold),
                .foregroundColor: phaseColor,
            ]
        )

        // 桁が変わるたびに幅が動くとメニューバー全体が揺れるため等幅数字で描く
        segment.append(
            NSAttributedString(
                string: " \(appState.pomodoro.remainingSeconds.mmssString)",
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
                    .foregroundColor: isRunning ? NSColor.labelColor : NSColor.secondaryLabelColor,
                ]
            )
        )

        if let activeTask = appState.activeTask {
            segment.append(
                NSAttributedString(
                    string: " \(activeTask.title.ellipsized(maxCharacters: 7))",
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                        .foregroundColor: isRunning ? NSColor.labelColor : NSColor.secondaryLabelColor,
                    ]
                )
            )
        }

        return segment
    }

    private func menuBarTooltip() -> String {
        var lines: [String] = []

        if let saveFailureMessage = appState.saveFailureMessage {
            lines.append("変更を保存できていません: \(saveFailureMessage)")
        }

        if appState.pomodoro.phase != .idle {
            let status = "\(appState.pomodoroStatusTitle) \(appState.pomodoro.remainingSeconds.mmssString)"
            lines.append(appState.activeTask.map { "\(status) — \($0.title)" } ?? status)
        }

        let (tasks, overflow) = menuBarTasks()
        lines.append(contentsOf: tasks.map(menuTitle(for:)))

        if overflow > 0 {
            lines.append("ほか \(overflow) 件")
        }

        return lines.isEmpty ? "Tasktip" : lines.joined(separator: "\n")
    }

    // タイマー動作中は残り時間に幅を譲り、ピン留めタスクの表示枠を絞る。
    // タイマー対象のタスクは残り時間の側に名前が出るためここでは除外する
    private func menuBarTasks() -> (visible: [TaskItem], overflow: Int) {
        let isTimerVisible = appState.pomodoro.phase != .idle
        let excludedTaskID = isTimerVisible ? appState.pomodoro.activeTaskID : nil
        let limit = isTimerVisible ? 2 : 4

        let candidates = appState.activeTasks.filter { $0.id != excludedTaskID }
        return (Array(candidates.prefix(limit)), max(candidates.count - limit, 0))
    }

    private func projectName(for projectID: UUID?) -> String? {
        guard let projectID else { return nil }
        return appState.projects.first(where: { $0.id == projectID })?.name
    }

    private func projectColor(for projectID: UUID?) -> NSColor? {
        guard let projectID else { return nil }
        return appState.projects.first(where: { $0.id == projectID })?.color.nsColor
    }

    private func menuItem(title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func menuTitle(for task: TaskItem) -> String {
        if let projectName = projectName(for: task.projectID) {
            return "\(task.title) (\(projectName))"
        }

        return task.title
    }
}
