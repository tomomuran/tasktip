import SwiftUI

struct TaskListSectionView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        let incompleteRows = appState.incompleteVisibleTasks.map { TaskRowReference(task: $0, section: .incomplete) }
        let completedRows = appState.completedVisibleTasks.map { TaskRowReference(task: $0, section: .completed) }
        let animationFingerprint = incompleteRows.map(\.id) + completedRows.map(\.id)

        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(title: "タスク", count: incompleteRows.count)

            ScrollView {
                LazyVStack(spacing: 8) {
                    if incompleteRows.isEmpty {
                        emptyState
                    } else {
                        ForEach(incompleteRows) { row in
                            TaskRowView(task: row.task, section: row.section)
                                .transition(.opacity)
                        }
                    }

                    if !completedRows.isEmpty {
                        sectionHeader(title: "完了", count: completedRows.count)
                            .padding(.top, 12)

                        ForEach(completedRows) { row in
                            TaskRowView(task: row.task, section: row.section)
                                .transition(.opacity)
                        }
                    }
                }
                .padding(.bottom, 8)
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: animationFingerprint)
            }
        }
        .padding(16)
        .cardSurface()
    }

    private func sectionHeader(title: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            Text("\(count)")
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.tertiary)

            Spacer()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)

            Text("タスクはありません")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)

            Text("上の入力欄からEnterですぐに追加できます")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }
}

private enum TaskSection: String {
    case incomplete
    case completed
}

private struct TaskRowReference: Identifiable {
    let task: TaskItem
    let section: TaskSection

    var id: String {
        "\(section.rawValue)-\(task.id.uuidString)"
    }
}

private struct TaskRowView: View {
    @EnvironmentObject private var appState: AppState
    @State private var isHovering = false
    // 削除でストアから消えた後も exit transition 中は描画が続くため、
    // 親から受け取ったスナップショットで表示する（appState を都度引くと EmptyView に潰れる）
    let task: TaskItem
    let section: TaskSection

    var body: some View {
        let isTimerTask = appState.pomodoro.activeTaskID == task.id && appState.pomodoro.phase != .idle
        let actionsVisible = isHovering || isTimerTask

        HStack(alignment: .center, spacing: 10) {
            checkButton

            VStack(alignment: .leading, spacing: 6) {
                TextField(
                    "タスク名",
                    text: Binding(
                        get: { appState.task(for: task.id)?.title ?? task.title },
                        set: { appState.updateTaskTitle(task.id, title: $0) }
                    )
                )
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .medium))
                .strikethrough(task.isCompleted)
                .foregroundStyle(task.isCompleted ? .secondary : .primary)

                metaRow
            }

            actionButtons(isTimerTask: isTimerTask)
                .opacity(actionsVisible ? 1 : 0)
                .allowsHitTesting(actionsVisible)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(backgroundFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(borderColor, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture {
            guard !task.isCompleted else { return }
            withAnimation(.easeOut(duration: 0.15)) {
                appState.toggleTaskActive(task.id)
            }
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }

    private var checkButton: some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                appState.toggleTaskCompletion(task.id)
            }
        } label: {
            Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(task.isCompleted ? Theme.accent : .secondary)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(task.isCompleted ? "未完了に戻す" : "完了にする")
        .help(task.isCompleted ? "未完了に戻す" : "完了にする")
    }

    private var metaRow: some View {
        HStack(spacing: 6) {
            projectMenu
            dueDateMenu

            if task.isActive && !task.isCompleted {
                PillLabel(icon: "pin.fill", title: "メニューバー", tint: Theme.accent)
            }

            Spacer(minLength: 0)
        }
    }

    private var dueDateMenu: some View {
        let isUrgent = task.dueUrgency() != .none

        return Menu {
            Button("期限なし") {
                appState.setTaskDueDate(task.id, dueDate: nil)
            }

            Button("今日") {
                appState.setTaskDueDate(task.id, dueDate: Date())
            }

            Button("明日") {
                appState.setTaskDueDate(task.id, dueDate: Calendar.current.date(byAdding: .day, value: 1, to: Date()))
            }

            Button("1週間後") {
                appState.setTaskDueDate(task.id, dueDate: Calendar.current.date(byAdding: .day, value: 7, to: Date()))
            }
        } label: {
            PillLabel(
                icon: "calendar",
                title: task.dueDateLabel(),
                tint: isUrgent ? task.dueDateColor() : nil,
                showsChevron: true
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("期限: \(task.dueDateLabel())")
        .help("期限を変更")
    }

    private var projectMenu: some View {
        let project = appState.projects.first(where: { $0.id == task.projectID })
        let archivedProjects = appState.archivedProjects
        let isArchivedProject = project?.isArchived == true

        return Menu {
            Button("未分類") {
                appState.assignTask(task.id, to: nil)
            }

            Divider()

            ForEach(appState.activeProjects) { candidate in
                Button(candidate.name) {
                    appState.assignTask(task.id, to: candidate.id)
                }
            }

            if !archivedProjects.isEmpty {
                Divider()

                Menu("アーカイブ") {
                    ForEach(archivedProjects) { candidate in
                        Button(candidate.name) {
                            appState.assignTask(task.id, to: candidate.id)
                        }
                    }
                }
            }
        } label: {
            PillLabel(
                icon: isArchivedProject ? "archivebox" : nil,
                dotColor: isArchivedProject ? nil : (project?.color.accentColor ?? Color.secondary),
                title: project?.name ?? "未分類",
                showsChevron: true
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("プロジェクト: \(project?.name ?? "未分類")")
        .help("プロジェクトを変更")
    }

    private func actionButtons(isTimerTask: Bool) -> some View {
        HStack(spacing: 2) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    appState.toggleTaskActive(task.id)
                }
            } label: {
                Image(systemName: task.isActive ? "pin.fill" : "pin")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(IconButtonStyle(size: 26, tint: task.isActive ? Theme.accent : nil))
            .disabled(task.isCompleted)
            .accessibilityLabel(task.isActive ? "メニューバーから外す" : "メニューバーに表示")
            .help(task.isActive ? "メニューバーから外す" : "メニューバーに表示")

            Button {
                appState.handlePomodoroButton(for: task.id)
            } label: {
                Image(systemName: appState.pomodoroButtonSymbol(for: task.id))
                    .font(.system(size: 13, weight: .medium))
            }
            .buttonStyle(IconButtonStyle(size: 26, tint: isTimerTask ? Theme.accent : nil))
            .disabled(task.isCompleted)
            .accessibilityLabel(isTimerTask ? (appState.pomodoro.isRunning ? "タイマーを一時停止" : "タイマーを再開") : "このタスクで集中を開始")
            .help(isTimerTask ? (appState.pomodoro.isRunning ? "タイマーを一時停止" : "タイマーを再開") : "このタスクで集中を開始")

            Button(role: .destructive) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    appState.deleteTask(task.id)
                }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(IconButtonStyle(size: 26, isDestructive: true))
            .accessibilityLabel("タスクを削除")
            .help("削除")
        }
    }

    private var backgroundFill: Color {
        if task.isActive && !task.isCompleted {
            return Theme.accent.opacity(isHovering ? 0.14 : 0.10)
        }

        return Color.primary.opacity(isHovering ? 0.07 : 0.04)
    }

    private var borderColor: Color {
        if task.isActive && !task.isCompleted {
            return Theme.accent.opacity(0.4)
        }

        return Theme.cardStroke
    }
}
