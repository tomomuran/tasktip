import SwiftUI

struct SidebarPanelView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            pomodoroSection
            projectFilterSection
        }
    }

    private var phaseColor: Color {
        switch appState.pomodoro.phase {
        case .focus:
            return Theme.accent
        case .breakPhase:
            return Theme.breakColor
        case .idle:
            return .secondary
        }
    }

    private var ringProgress: Double {
        guard appState.pomodoro.phase != .idle else { return 1 }
        let total = Double(appState.pomodoro.phase.totalSeconds)
        return max(0, min(1, Double(appState.pomodoro.remainingSeconds) / total))
    }

    private var pomodoroSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("集中タイマー")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.07), lineWidth: 6)

                    Circle()
                        .trim(from: 0, to: ringProgress)
                        .stroke(
                            appState.pomodoro.phase == .idle ? Color.primary.opacity(0.12) : phaseColor,
                            style: StrokeStyle(lineWidth: 6, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: ringProgress)

                    Text(appState.pomodoro.remainingSeconds.mmssString)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                .frame(width: 84, height: 84)

                VStack(alignment: .leading, spacing: 4) {
                    Text(appState.pomodoroStatusTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(appState.pomodoro.phase == .idle ? Color.secondary : phaseColor)

                    Text(appState.pomodoroCurrentTaskTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .foregroundStyle(appState.activeTask == nil ? Color.secondary : Color.primary)
                        .help(appState.pomodoroCurrentTaskTitle)

                    Text(appState.pomodoroStatusSummary)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            controls
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    @ViewBuilder
    private var controls: some View {
        if appState.pomodoro.phase == .idle {
            pomodoroTaskMenu(title: "タスクを選んで開始", prominent: true)
        } else {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    if appState.canPausePomodoro {
                        Button("一時停止") {
                            appState.pausePomodoro()
                        }
                        .buttonStyle(CapsuleButtonStyle(prominence: .primary))
                    }

                    if appState.canResumePomodoro {
                        Button("再開") {
                            appState.resumePomodoro()
                        }
                        .buttonStyle(CapsuleButtonStyle(prominence: .primary))
                    }

                    if appState.canSkipPomodoroPhase {
                        Button("スキップ") {
                            appState.skipPomodoroPhase()
                        }
                        .buttonStyle(CapsuleButtonStyle())
                    }

                    if appState.canResetPomodoro {
                        Button("リセット") {
                            appState.resetPomodoro()
                        }
                        .buttonStyle(CapsuleButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity)

                pomodoroTaskMenu(title: "別タスクで開始", prominent: false)
            }
        }
    }

    private var projectFilterSection: some View {
        let activeProjects = appState.activeProjects
        let archivedIncompleteCount = appState.archivedIncompleteCount

        return VStack(alignment: .leading, spacing: 10) {
            Text("プロジェクトで絞り込み")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            ScrollView(showsIndicators: activeProjects.count > 4) {
                VStack(spacing: 4) {
                    ProjectFilterRow(
                        title: "すべて",
                        color: .secondary,
                        isSelected: appState.selectedProjectID == nil,
                        count: totalIncompleteCount
                    ) {
                        appState.selectProject(nil)
                    }

                    ForEach(activeProjects) { project in
                        ProjectFilterRow(
                            title: project.name,
                            color: project.color.accentColor,
                            isSelected: appState.selectedProjectID == project.id,
                            count: incompleteCount(for: project.id)
                        ) {
                            appState.selectProject(project.id)
                        }
                    }
                }
                .padding(.vertical, 1)
            }
            .frame(maxHeight: 220)

            // 「すべて」の件数とプロジェクト行の合計が合わない理由を明示する
            if archivedIncompleteCount > 0 {
                Text("アーカイブ済みプロジェクトに未完了 \(archivedIncompleteCount) 件")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    private var totalIncompleteCount: Int {
        appState.tasks.filter { !$0.isCompleted }.count
    }

    private func incompleteCount(for projectID: UUID) -> Int {
        appState.tasks.filter { task in
            guard task.isCompleted == false else { return false }
            return task.projectID == projectID
        }.count
    }

    private func pomodoroTaskMenu(title: String, prominent: Bool) -> some View {
        Menu {
            if appState.pomodoroCandidateTasks.isEmpty {
                Text("未完了タスクがありません")
            } else {
                ForEach(appState.pomodoroCandidateTasks) { task in
                    Button {
                        appState.startPomodoro(taskID: task.id)
                    } label: {
                        pomodoroTaskMenuRow(task)
                    }
                }

                if appState.hasMorePomodoroCandidateTasks {
                    Divider()
                    Text("続きは右クリックメニューか一覧から選択")
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "play.fill")
                    .font(.system(size: 10, weight: .semibold))

                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(prominent ? Theme.accentFill : Theme.controlFill)
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .disabled(appState.pomodoroCandidateTasks.isEmpty)
        .opacity(appState.pomodoroCandidateTasks.isEmpty ? 0.45 : 1)
        .accessibilityLabel(title)
    }

    private func pomodoroTaskMenuRow(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(task.title)
                .font(.system(size: 12, weight: .semibold))

            Text(projectName(for: task.projectID))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private func projectName(for projectID: UUID?) -> String {
        guard let projectID,
              let project = appState.projects.first(where: { $0.id == projectID }) else {
            return "未分類"
        }

        return project.isArchived ? "\(project.name)（アーカイブ済み）" : project.name
    }
}

private struct ProjectFilterRow: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    let title: String
    let color: Color
    let isSelected: Bool
    let count: Int
    let action: () -> Void

    var body: some View {
        HoverReader { isHovering in
            Button(action: action) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(color)
                        .frame(width: 8, height: 8)

                    Text(title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .lineLimit(1)

                    Spacer()

                    Text("\(count)")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isSelected ? color.opacity(0.16) : (isHovering ? Theme.hoverFill : Color.clear))
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityLabel("プロジェクトで絞り込み: \(title)、未完了 \(count) 件")
            .animation(accessibilityReduceMotion ? nil : .easeOut(duration: 0.18), value: isSelected)
        }
    }
}
