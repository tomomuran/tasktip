import Foundation
import UserNotifications

@MainActor
final class PomodoroController {
    private enum NotificationID {
        static let phaseEnd = "taskbar.pomodoro.phase-end"
        static let transition = "taskbar.pomodoro.transition"
    }

    private let center: UNUserNotificationCenter? = Bundle.main.bundleIdentifier != nil
        ? UNUserNotificationCenter.current()
        : nil
    private var timer: Timer?

    private(set) var currentState: PomodoroState
    var onStateChange: ((PomodoroState) -> Void)?

    init(initialState: PomodoroState) {
        currentState = Self.reconcile(initialState)

        if currentState.isRunning {
            startTimer()
            schedulePhaseEndNotification(for: currentState)
        }
    }

    func startFocus(taskID: UUID?) {
        currentState.phase = .focus
        currentState.isRunning = true
        currentState.remainingSeconds = PomodoroState.focusDuration
        currentState.endDate = Date().addingTimeInterval(TimeInterval(PomodoroState.focusDuration))
        currentState.activeTaskID = taskID

        startTimer()
        schedulePhaseEndNotification(for: currentState)
        emit()
    }

    func resume() {
        guard currentState.isRunning == false, currentState.phase != .idle else { return }

        currentState.isRunning = true
        currentState.endDate = Date().addingTimeInterval(TimeInterval(currentState.remainingSeconds))

        startTimer()
        schedulePhaseEndNotification(for: currentState)
        emit()
    }

    func pause() {
        guard currentState.isRunning else { return }

        currentState.remainingSeconds = remainingSeconds(for: currentState)
        currentState.isRunning = false
        currentState.endDate = nil

        stopTimer()
        center?.removePendingNotificationRequests(withIdentifiers: [NotificationID.phaseEnd])
        emit()
    }

    func skipPhase() {
        guard currentState.phase != .idle else { return }

        center?.removePendingNotificationRequests(withIdentifiers: [NotificationID.phaseEnd, NotificationID.transition])
        let shouldRunNextPhase = currentState.isRunning

        switch currentState.phase {
        case .focus:
            currentState.phase = .breakPhase
            currentState.remainingSeconds = PomodoroState.breakDuration
            currentState.isRunning = shouldRunNextPhase
            currentState.endDate = shouldRunNextPhase
                ? Date().addingTimeInterval(TimeInterval(PomodoroState.breakDuration))
                : nil

            if shouldRunNextPhase {
                startTimer()
                schedulePhaseEndNotification(for: currentState)
            } else {
                stopTimer()
            }
        case .breakPhase:
            currentState = .idle
            stopTimer()
        case .idle:
            break
        }

        emit()
    }

    func reset() {
        currentState = .idle
        stopTimer()
        center?.removePendingNotificationRequests(withIdentifiers: [NotificationID.phaseEnd, NotificationID.transition])
        emit()
    }

    private func startTimer() {
        stopTimer()

        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.handleTick()
            }
        }

        RunLoop.main.add(timer!, forMode: .common)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func handleTick() {
        guard currentState.isRunning else { return }

        let remaining = remainingSeconds(for: currentState)
        if remaining > 0 {
            currentState.remainingSeconds = remaining
            emit()
            return
        }

        transitionToNextPhase()
    }

    private func transitionToNextPhase() {
        switch currentState.phase {
        case .focus:
            currentState.phase = .breakPhase
            currentState.isRunning = true
            currentState.remainingSeconds = PomodoroState.breakDuration
            currentState.endDate = Date().addingTimeInterval(TimeInterval(PomodoroState.breakDuration))
            scheduleTransitionNotification(title: "集中終了", body: "5分休憩に入ります。")
            schedulePhaseEndNotification(for: currentState)
            emit()
        case .breakPhase:
            currentState = .idle
            stopTimer()
            center?.removePendingNotificationRequests(withIdentifiers: [NotificationID.phaseEnd])
            scheduleTransitionNotification(title: "休憩終了", body: "次のタスクに戻れます。")
            emit()
        case .idle:
            reset()
        }
    }

    private func remainingSeconds(for state: PomodoroState) -> Int {
        guard let endDate = state.endDate else { return state.remainingSeconds }
        return max(Int(ceil(endDate.timeIntervalSinceNow)), 0)
    }

    private func schedulePhaseEndNotification(for state: PomodoroState) {
        guard state.isRunning else { return }

        center?.removePendingNotificationRequests(withIdentifiers: [NotificationID.phaseEnd])

        let content = UNMutableNotificationContent()
        content.title = state.phase == .focus ? "集中終了" : "休憩終了"
        content.body = state.phase == .focus ? "5分休憩へ切り替わります。" : "ポモドーロが完了しました。"
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: TimeInterval(max(state.remainingSeconds, 1)),
            repeats: false
        )
        let request = UNNotificationRequest(
            identifier: NotificationID.phaseEnd,
            content: content,
            trigger: trigger
        )

        center?.add(request)
    }

    private func scheduleTransitionNotification(title: String, body: String) {
        center?.removePendingNotificationRequests(withIdentifiers: [NotificationID.transition])

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: NotificationID.transition,
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        )

        center?.add(request)
    }

    private func emit() {
        onStateChange?(currentState)
    }

    static func reconcile(_ state: PomodoroState) -> PomodoroState {
        guard state.isRunning, let endDate = state.endDate else {
            return state.phase == .idle ? .idle : state
        }

        let remaining = Int(ceil(endDate.timeIntervalSinceNow))
        if remaining > 0 {
            var updatedState = state
            updatedState.remainingSeconds = remaining
            return updatedState
        }

        switch state.phase {
        case .focus:
            let breakRemaining = PomodoroState.breakDuration + remaining
            guard breakRemaining > 0 else { return .idle }

            return PomodoroState(
                phase: .breakPhase,
                isRunning: true,
                remainingSeconds: breakRemaining,
                endDate: Date().addingTimeInterval(TimeInterval(breakRemaining)),
                activeTaskID: state.activeTaskID
            )
        case .breakPhase:
            return .idle
        case .idle:
            return .idle
        }
    }
}
