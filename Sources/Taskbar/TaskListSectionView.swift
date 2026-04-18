import SwiftUI

struct TaskListSectionView: View {
    @EnvironmentObject private var appState: AppState

    private var incompleteRows: [TaskRowReference] {
        appState.incompleteVisibleTasks.map { TaskRowReference(taskID: $0.id, section: .incomplete) }
    }

    private var completedRows: [TaskRowReference] {
        appState.completedVisibleTasks.map { TaskRowReference(taskID: $0.id, section: .completed) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "Tasks", count: appState.incompleteVisibleTasks.count)

            ScrollView {
                LazyVStack(spacing: 10) {
                    if incompleteRows.isEmpty {
                        emptyState
                    } else {
                        ForEach(incompleteRows) { row in
                            TaskRowView(taskID: row.taskID, section: row.section)
                        }
                    }

                    if !completedRows.isEmpty {
                        sectionHeader(title: "Completed", count: completedRows.count)
                            .padding(.top, 10)

                        ForEach(completedRows) { row in
                            TaskRowView(taskID: row.taskID, section: row.section)
                        }
                    }
                }
                .padding(.bottom, 10)
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func sectionHeader(title: String, count: Int) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            Spacer()

            Text("\(count)")
                .font(.system(size: 12, weight: .bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.08), in: Capsule())
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("まだタスクがありません")
                .font(.system(size: 15, weight: .semibold))

            Text("上の入力欄から追加すると、ここに一覧表示されます。")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private enum TaskSection: String {
    case incomplete
    case completed
}

private struct TaskRowReference: Identifiable {
    let taskID: UUID
    let section: TaskSection

    var id: String {
        "\(section.rawValue)-\(taskID.uuidString)"
    }
}

private struct TaskRowView: View {
    @EnvironmentObject private var appState: AppState
    let taskID: UUID
    let section: TaskSection

    var body: some View {
        Group {
            if let task = appState.task(for: taskID) {
                rowBody(task: task)
            }
        }
        .id("\(section.rawValue)-\(taskID.uuidString)")
    }

    @ViewBuilder
    private func rowBody(task: TaskItem) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(cardBackgroundColor(task: task))

            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(cardBorderColor(task: task), lineWidth: 1)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Button {
                        appState.toggleTaskCompletion(task.id)
                    } label: {
                        Image(systemName: task.isCompleted ? "checkmark.circle" : "circle")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(task.isCompleted ? Color.green : Color.white.opacity(0.75))
                    }
                    .buttonStyle(.plain)

                    TextField(
                        "タスク名",
                        text: Binding(
                            get: { appState.task(for: taskID)?.title ?? "" },
                            set: { appState.updateTaskTitle(task.id, title: $0) }
                        )
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .medium))
                    .strikethrough(task.isCompleted)
                    .foregroundStyle(task.isCompleted ? .secondary : .primary)

                    Button {
                        appState.handlePomodoroButton(for: task.id)
                    } label: {
                        Image(systemName: appState.pomodoroButtonSymbol(for: task.id))
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .disabled(task.isCompleted)
                    .opacity(task.isCompleted ? 0.35 : 1)

                    Button(role: .destructive) {
                        appState.deleteTask(task.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 10) {
                    if let project = appState.projects.first(where: { $0.id == task.projectID }) {
                        pill(title: project.name, color: project.color.accentColor)
                    } else {
                        pill(title: "未分類", color: .secondary)
                    }

                    dueDateMenu(task: task)

                    projectMenu(task: task)

                    if task.isActive {
                        pill(title: "アクティブ", color: .orange)
                    }

                    Spacer()
                }
            }
            .padding(12)
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {
            guard let currentTask = appState.task(for: taskID), !currentTask.isCompleted else { return }
            appState.toggleTaskActive(currentTask.id)
        }
        .shadow(color: task.isActive ? Color.orange.opacity(0.16) : .clear, radius: 12, x: 0, y: 6)
    }

    private func dueDateMenu(task: TaskItem) -> some View {
        Menu {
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
            pill(title: task.dueDateLabel(), color: task.dueDateColor())
        }
        .menuStyle(.borderlessButton)
    }

    private func projectMenu(task: TaskItem) -> some View {
        Menu {
            Button("未分類") {
                appState.assignTask(task.id, to: nil)
            }

            ForEach(appState.projects.sorted(by: { $0.sortOrder < $1.sortOrder })) { project in
                Button(project.name) {
                    appState.assignTask(task.id, to: project.id)
                }
            }
        } label: {
            pill(title: "移動", color: .secondary)
        }
        .menuStyle(.borderlessButton)
    }

    private func pill(title: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)

            Text(title)
                .font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.05), in: Capsule())
    }

    private func cardBackgroundColor(task: TaskItem) -> Color {
        guard task.isActive else { return Color.white.opacity(0.05) }
        return Color.orange.opacity(task.isCompleted ? 0.08 : 0.18)
    }

    private func cardBorderColor(task: TaskItem) -> Color {
        guard task.isActive else { return Color.white.opacity(0.08) }
        return Color.orange.opacity(task.isCompleted ? 0.22 : 0.7)
    }
}
