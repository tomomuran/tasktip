import AppKit
import Combine
import SwiftUI

@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let appState: AppState
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var cancellables = Set<AnyCancellable>()
    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?

    init(appState: AppState) {
        self.appState = appState
        super.init()
        configure()
        bindState()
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
        popover.contentSize = NSSize(width: 860, height: 560)
        popover.contentViewController = NSHostingController(
            rootView: PopoverRootView(
                onClose: { [weak self] in self?.popover.performClose(nil) },
                onQuit: { [weak self] in self?.terminate() }
            )
            .environmentObject(appState)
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

    func popoverDidClose(_ notification: Notification) {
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

        if isStatusItemClick(locationInWindow: locationInWindow, window: window) {
            return
        }

        if isPopoverClick(locationInWindow: locationInWindow, window: window) {
            return
        }

        popover.performClose(nil)
    }

    private func handleOutsideClick(atScreenPoint screenPoint: NSPoint) {
        guard popover.isShown else { return }

        if isStatusItemClick(screenPoint: screenPoint) || isPopoverClick(screenPoint: screenPoint) {
            return
        }

        popover.performClose(nil)
    }

    private func isStatusItemClick(locationInWindow: NSPoint, window: NSWindow?) -> Bool {
        guard let button = statusItem.button,
              let buttonWindow = button.window,
              window === buttonWindow else {
            return false
        }

        let pointInButton = button.convert(locationInWindow, from: nil)
        return button.bounds.contains(pointInButton)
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

    private func isPopoverClick(locationInWindow: NSPoint, window: NSWindow?) -> Bool {
        guard let popoverWindow = popover.contentViewController?.view.window,
              let window else {
            return false
        }

        if window === popoverWindow {
            let contentPoint = popoverWindow.contentView?.convert(locationInWindow, from: nil) ?? locationInWindow
            return popoverWindow.contentView?.bounds.contains(contentPoint) ?? false
        }

        if isDescendantSheet(window, of: popoverWindow) {
            let contentPoint = window.contentView?.convert(locationInWindow, from: nil) ?? locationInWindow
            return window.contentView?.bounds.contains(contentPoint) ?? false
        }

        return false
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

    private func isDescendantSheet(_ window: NSWindow, of root: NSWindow) -> Bool {
        var parent: NSWindow? = window.sheetParent
        while let current = parent {
            if current === root { return true }
            parent = current.sheetParent
        }
        return false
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
        let tasks = displayTasks(maxCount: 4)
        guard !tasks.isEmpty else {
            return NSAttributedString(
                string: "Tasktip",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                    .foregroundColor: NSColor.labelColor,
                ]
            )
        }

        let title = NSMutableAttributedString()
        let textAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.labelColor,
        ]

        for (index, task) in tasks.enumerated() {
            if index > 0 {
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
                    string: " \(task.title.menuBarEllipsized(maxCharacters: 7))",
                    attributes: textAttributes
                )
            )
        }

        let overflow = overflowTaskCount(maxCount: 4)
        if overflow > 0 {
            title.append(
                NSAttributedString(
                    string: "  +\(overflow)",
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                        .foregroundColor: NSColor.secondaryLabelColor,
                    ]
                )
            )
        }

        return title
    }

    private func menuBarTooltip() -> String {
        let tasks = displayTasks(maxCount: 4)
        guard !tasks.isEmpty else {
            return "Tasktip"
        }

        let visibleNames = tasks.map { task in
            if let projectName = projectName(for: task.projectID) {
                return "\(task.title) (\(projectName))"
            }
            return task.title
        }.joined(separator: "\n")
        let overflow = overflowTaskCount(maxCount: 4)

        if overflow > 0 {
            return "\(visibleNames)\nほか \(overflow) 件"
        }

        return visibleNames
    }

    private func displayTasks(maxCount: Int) -> [TaskItem] {
        Array(appState.activeTasks.prefix(maxCount))
    }

    private func overflowTaskCount(maxCount: Int) -> Int {
        max(appState.activeTasks.count - maxCount, 0)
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
