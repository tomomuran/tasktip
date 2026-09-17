import Foundation
import UserNotifications

@MainActor
final class PomodoroController {
    private enum NotificationID {
        static let focusEnd = "taskbar.pomodoro.focus-end"
        static let breakEnd = "taskbar.pomodoro.break-end"
        static let all = [
            focusEnd,
            breakEnd,
            "taskbar.pomodoro.phase-end",
            "taskbar.pomodoro.transition",
        ]
    }

    private let center: UNUserNotificationCenter? = Bundle.main.bundleIdentifier != nil
        ? UNUserNotificationCenter.current()
        : nil
    private var timer: Timer?
    private let now: () -> Date

    private(set) var currentState: PomodoroState
    var onStateChange: ((PomodoroState) -> Void)?

    init(initialState: PomodoroState, now: @escaping () -> Date = Date.init) {
        self.now = now
        let date = now()
        currentState = Self.reconcile(initialState, now: date)
        replacePhaseEndNotifications(at: date)

        if currentState.isRunning {
            startTimer()
        }
    }

    func startFocus(taskID: UUID?) {
        let date = now()
        currentState.phase = .focus
        currentState.isRunning = true
        currentState.remainingSeconds = PomodoroState.focusDuration
        currentState.endDate = date.addingTimeInterval(TimeInterval(PomodoroState.focusDuration))
        currentState.activeTaskID = taskID

        startTimer()
        replacePhaseEndNotifications(at: date)
        emit()
    }

    func resume() {
        let date = now()
        update(at: date)
        guard currentState.isRunning == false, currentState.phase != .idle else { return }

        currentState.isRunning = true
        currentState.endDate = date.addingTimeInterval(TimeInterval(currentState.remainingSeconds))

        startTimer()
        replacePhaseEndNotifications(at: date)
        emit()
    }

    func pause() {
        let date = now()
        update(at: date)
        guard currentState.isRunning else { return }

        currentState.isRunning = false
        currentState.endDate = nil

        stopTimer()
        replacePhaseEndNotifications(at: date)
        emit()
    }

    func skipPhase() {
        let date = now()
        update(at: date)
        guard currentState.phase != .idle else { return }

        let shouldRunNextPhase = currentState.isRunning

        switch currentState.phase {
        case .focus:
            currentState.phase = .breakPhase
            currentState.remainingSeconds = PomodoroState.breakDuration
            currentState.isRunning = shouldRunNextPhase
            currentState.endDate = shouldRunNextPhase
                ? date.addingTimeInterval(TimeInterval(PomodoroState.breakDuration))
                : nil

            if shouldRunNextPhase {
                startTimer()
            } else {
                stopTimer()
            }
        case .breakPhase:
            currentState = .idle
            stopTimer()
        case .idle:
            break
        }

        replacePhaseEndNotifications(at: date)
        emit()
    }

    func reset() {
        currentState = .idle
        stopTimer()
        replacePhaseEndNotifications(at: now())
        emit()
    }

    private func startTimer() {
        stopTimer()

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.update()
            }
        }

        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    func update() {
        update(at: now())
    }

    private func update(at date: Date) {
        guard currentState.isRunning else { return }
        currentState = Self.reconcile(currentState, now: date)
        if !currentState.isRunning {
            stopTimer()
        }
        // 終了通知は各期限で予約済み。自然な遷移で取り消すと、配信前の通知を消してしまう。
        emit()
    }

    private func replacePhaseEndNotifications(at date: Date) {
        // 旧バージョンの二重通知も、起動・操作時に残さず解除する。
        center?.removePendingNotificationRequests(withIdentifiers: NotificationID.all)
        for request in Self.phaseEndNotifications(for: currentState, now: date) {
            center?.add(request)
        }
    }

    static func phaseEndNotifications(for state: PomodoroState, now: Date) -> [UNNotificationRequest] {
        guard state.isRunning, state.phase != .idle, let endDate = state.endDate else { return [] }

        var deadlines: [(id: String, date: Date, title: String, body: String)] = []
        if state.phase == .focus {
            deadlines.append((NotificationID.focusEnd, endDate, "集中終了", "5分休憩へ切り替わります。"))
        }
        let breakEndDate = state.phase == .focus
            ? endDate.addingTimeInterval(TimeInterval(PomodoroState.breakDuration))
            : endDate
        deadlines.append((NotificationID.breakEnd, breakEndDate, "休憩終了", "ポモドーロが完了しました。"))

        return deadlines.compactMap { deadline in
            let interval = deadline.date.timeIntervalSince(now)
            guard interval > 0 else { return nil }

            let content = UNMutableNotificationContent()
            content.title = deadline.title
            content.body = deadline.body
            content.sound = .default
            return UNNotificationRequest(
                identifier: deadline.id,
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            )
        }
    }

    private func emit() {
        onStateChange?(currentState)
    }

    static func reconcile(_ state: PomodoroState, now: Date = Date()) -> PomodoroState {
        guard state.phase != .idle else { return .idle }
        guard state.isRunning, let endDate = state.endDate else {
            return state
        }

        let remaining = Int(ceil(endDate.timeIntervalSince(now)))
        if remaining > 0 {
            var updatedState = state
            updatedState.remainingSeconds = remaining
            return updatedState
        }

        switch state.phase {
        case .focus:
            let breakEndDate = endDate.addingTimeInterval(TimeInterval(PomodoroState.breakDuration))
            let breakRemaining = Int(ceil(breakEndDate.timeIntervalSince(now)))
            guard breakRemaining > 0 else { return .idle }

            return PomodoroState(
                phase: .breakPhase,
                isRunning: true,
                remainingSeconds: breakRemaining,
                endDate: breakEndDate,
                activeTaskID: state.activeTaskID
            )
        case .breakPhase:
            return .idle
        case .idle:
            return .idle
        }
    }
}
