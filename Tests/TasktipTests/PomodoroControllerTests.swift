import Foundation
import Testing
import UserNotifications
@testable import Tasktip

@MainActor
struct PomodoroControllerTests {
    private let focusEnd = Date(timeIntervalSince1970: 1_800_000_000)
    private let taskID = UUID()

    private func focusState() -> PomodoroState {
        PomodoroState(
            phase: .focus,
            isRunning: true,
            remainingSeconds: PomodoroState.focusDuration,
            endDate: focusEnd,
            activeTaskID: taskID
        )
    }

    @Test(arguments: [-0.25, 0, 120, 299.75, 300, 600])
    func reconcilesFocusAndBreakDeadlines(elapsed: TimeInterval) {
        let state = PomodoroController.reconcile(focusState(), now: focusEnd.addingTimeInterval(elapsed))

        if elapsed < 0 {
            #expect(state.phase == .focus)
            #expect(state.remainingSeconds == 1)
            #expect(state.endDate == focusEnd)
        } else if elapsed < 300 {
            #expect(state.phase == .breakPhase)
            #expect(state.remainingSeconds == Int(ceil(300 - elapsed)))
            #expect(state.endDate == focusEnd.addingTimeInterval(300))
            #expect(state.activeTaskID == taskID)
            #expect(state.isRunning)
        } else {
            #expect(state.phase == .idle)
            #expect(!state.isRunning)
            #expect(state.endDate == nil)
            #expect(state.activeTaskID == nil)
        }
    }

    @Test(arguments: [-0.25, 0, 60])
    func reconcilesBreakDeadline(elapsed: TimeInterval) {
        let breakState = PomodoroState(
            phase: .breakPhase,
            isRunning: true,
            remainingSeconds: 300,
            endDate: focusEnd,
            activeTaskID: taskID
        )
        let state = PomodoroController.reconcile(breakState, now: focusEnd.addingTimeInterval(elapsed))

        #expect(state.phase == (elapsed < 0 ? .breakPhase : .idle))
        #expect(state.isRunning == (elapsed < 0))
        #expect(state.remainingSeconds == (elapsed < 0 ? 1 : PomodoroState.focusDuration))
    }

    @Test
    func keepsExactDeadlineAcrossRepeatedReconciliation() {
        let date = focusEnd.addingTimeInterval(120.25)
        let first = PomodoroController.reconcile(focusState(), now: date)
        let second = PomodoroController.reconcile(first, now: date.addingTimeInterval(0.5))

        #expect(first.remainingSeconds == 180)
        #expect(second.remainingSeconds == 180)
        #expect(first.endDate == focusEnd.addingTimeInterval(300))
        #expect(second.endDate == first.endDate)
    }

    @Test
    func pausedTimeDoesNotElapse() {
        var paused = focusState()
        paused.isRunning = false
        paused.remainingSeconds = 42
        paused.endDate = nil

        let state = PomodoroController.reconcile(paused, now: focusEnd.addingTimeInterval(3_600))

        #expect(state.phase == .focus)
        #expect(state.remainingSeconds == 42)
        #expect(!state.isRunning)
        #expect(state.endDate == nil)
        #expect(state.activeTaskID == taskID)
    }

    @Test(arguments: [120.25, 600])
    func delayedUpdateMatchesStartup(elapsed: TimeInterval) {
        let clock = PomodoroTestClock(focusEnd.addingTimeInterval(-60))
        let initialState = focusState()
        let controller = PomodoroController(initialState: initialState, now: { clock.date })
        defer { controller.reset() }

        clock.date = focusEnd.addingTimeInterval(elapsed)
        controller.update()
        let restored = PomodoroController(initialState: initialState, now: { clock.date })
        defer { restored.reset() }

        #expect(controller.currentState.phase == restored.currentState.phase)
        #expect(controller.currentState.remainingSeconds == restored.currentState.remainingSeconds)
        #expect(controller.currentState.endDate == restored.currentState.endDate)
        #expect(controller.currentState.isRunning == restored.currentState.isRunning)
        #expect(controller.currentState.activeTaskID == restored.currentState.activeTaskID)
    }

    @Test
    func pauseAndResumeUseThePhaseAtOperationTime() {
        let clock = PomodoroTestClock(focusEnd.addingTimeInterval(-60))
        let controller = PomodoroController(initialState: focusState(), now: { clock.date })
        defer { controller.reset() }

        clock.date = focusEnd.addingTimeInterval(120)
        controller.pause()

        #expect(controller.currentState.phase == .breakPhase)
        #expect(controller.currentState.remainingSeconds == 180)
        #expect(!controller.currentState.isRunning)
        #expect(controller.currentState.endDate == nil)

        clock.date = clock.date.addingTimeInterval(600)
        controller.resume()

        #expect(controller.currentState.phase == .breakPhase)
        #expect(controller.currentState.remainingSeconds == 180)
        #expect(controller.currentState.isRunning)
        #expect(controller.currentState.endDate == clock.date.addingTimeInterval(180))
    }

    @Test
    func pauseAfterBothDeadlinesCompletesTheSession() {
        let clock = PomodoroTestClock(focusEnd.addingTimeInterval(-60))
        let controller = PomodoroController(initialState: focusState(), now: { clock.date })
        defer { controller.reset() }

        clock.date = focusEnd.addingTimeInterval(600)
        controller.pause()

        #expect(controller.currentState.phase == .idle)
        #expect(!controller.currentState.isRunning)
        #expect(controller.currentState.activeTaskID == nil)
    }

    @Test
    func skipAfterFocusDeadlineSkipsTheCurrentBreak() {
        let clock = PomodoroTestClock(focusEnd.addingTimeInterval(-60))
        let controller = PomodoroController(initialState: focusState(), now: { clock.date })
        defer { controller.reset() }

        clock.date = focusEnd.addingTimeInterval(120)
        controller.skipPhase()

        #expect(controller.currentState.phase == .idle)
        #expect(!controller.currentState.isRunning)
        #expect(controller.currentState.activeTaskID == nil)
    }

    @Test
    func skippingPausedFocusKeepsTheBreakPaused() {
        let clock = PomodoroTestClock(focusEnd.addingTimeInterval(-60))
        let controller = PomodoroController(initialState: focusState(), now: { clock.date })
        defer { controller.reset() }
        controller.pause()

        clock.date = focusEnd.addingTimeInterval(600)
        controller.skipPhase()

        #expect(controller.currentState.phase == .breakPhase)
        #expect(controller.currentState.remainingSeconds == 300)
        #expect(!controller.currentState.isRunning)
        #expect(controller.currentState.endDate == nil)
    }

    @Test
    func schedulesOneNotificationForEachDeadline() throws {
        let requests = PomodoroController.phaseEndNotifications(
            for: focusState(),
            now: focusEnd.addingTimeInterval(-60)
        )

        #expect(requests.count == 2)
        #expect(Set(requests.map(\.identifier)).count == 2)
        #expect(requests.map { $0.content.title } == ["集中終了", "休憩終了"])
        let intervals = try requests.map { request in
            let trigger = try #require(request.trigger as? UNTimeIntervalNotificationTrigger)
            #expect(!trigger.repeats)
            return trigger.timeInterval
        }
        #expect(intervals == [60, 360])
    }

    @Test
    func neverSchedulesPastDeadlines() throws {
        let date = focusEnd.addingTimeInterval(120.25)
        let requests = PomodoroController.phaseEndNotifications(for: focusState(), now: date)
        let request = try #require(requests.first)
        let trigger = try #require(request.trigger as? UNTimeIntervalNotificationTrigger)

        #expect(requests.count == 1)
        #expect(request.content.title == "休憩終了")
        #expect(trigger.timeInterval == 179.75)
        #expect(PomodoroController.phaseEndNotifications(
            for: focusState(),
            now: focusEnd.addingTimeInterval(300)
        ).isEmpty)
    }

    @Test
    func pausedAndIdleStatesHaveNoScheduledNotifications() {
        var paused = focusState()
        paused.isRunning = false
        paused.endDate = nil

        #expect(PomodoroController.phaseEndNotifications(for: paused, now: focusEnd).isEmpty)
        #expect(PomodoroController.phaseEndNotifications(for: .idle, now: focusEnd).isEmpty)
    }
}

@MainActor
private final class PomodoroTestClock {
    var date: Date

    init(_ date: Date) {
        self.date = date
    }
}
