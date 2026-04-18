import SwiftUI

struct SidebarPanelView: View {
    @EnvironmentObject private var appState: AppState
    @State private var newProjectName = ""
    @State private var editingProjectID: UUID?
    @State private var editingProjectName = ""
    @State private var pendingDeleteProject: ProjectPreset?
    @FocusState private var focusedProjectID: UUID?

    private let projectGridColumns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            pomodoroSection
            projectSection
        }
        .confirmationDialog(
            "このプロジェクトを削除しますか？",
            isPresented: Binding(
                get: { pendingDeleteProject != nil },
                set: { isPresented in
                    if !isPresented {
                        pendingDeleteProject = nil
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            Button("削除", role: .destructive) {
                guard let pendingDeleteProject else { return }
                if editingProjectID == pendingDeleteProject.id {
                    cancelProjectRename()
                }
                appState.deleteProject(pendingDeleteProject.id)
                self.pendingDeleteProject = nil
            }

            Button("キャンセル", role: .cancel) {
                pendingDeleteProject = nil
            }
        } message: {
            Text("このプロジェクトのタスクは未分類に戻ります。")
        }
    }

    private var pomodoroSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pomodoro")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                Text(appState.pomodoroStatusTitle)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)

                Text(appState.pomodoro.remainingSeconds.mmssString)
                    .font(.system(size: 36, weight: .bold, design: .rounded))

                Text(appState.pomodoroCurrentTaskTitle)
                    .lineLimit(2)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)

                Text(appState.pomodoroStatusSummary)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.tertiary)
            }

            if appState.pomodoro.phase == .idle {
                pomodoroTaskMenu(title: "タスクを選んで開始")
            } else {
                HStack(spacing: 10) {
                    if appState.canPausePomodoro {
                        Button("一時停止") {
                            appState.pausePomodoro()
                        }
                        .buttonStyle(AccentCapsuleButtonStyle())
                    }

                    if appState.canResumePomodoro {
                        Button("再開") {
                            appState.resumePomodoro()
                        }
                        .buttonStyle(AccentCapsuleButtonStyle())
                    }

                    if appState.canSkipPomodoroPhase {
                        Button("スキップ") {
                            appState.skipPomodoroPhase()
                        }
                        .buttonStyle(SecondaryCapsuleButtonStyle())
                    }
                }

                HStack(spacing: 10) {
                    pomodoroTaskMenu(title: "別タスクで開始")

                    if appState.canResetPomodoro {
                        Button("リセット") {
                            appState.resetPomodoro()
                        }
                        .buttonStyle(SecondaryCapsuleButtonStyle())
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var projectSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Project Filter")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)

                Text("よく使うプロジェクトをすぐ切り替えられます")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.tertiary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    projectFilterChip(
                        title: "すべて",
                        color: .secondary,
                        isSelected: appState.selectedProjectID == nil,
                        count: totalIncompleteCount
                    ) {
                        appState.selectProject(nil)
                    }

                    ForEach(appState.projects.sorted(by: { $0.sortOrder < $1.sortOrder })) { project in
                        projectFilterChip(
                            title: project.name,
                            color: project.color.accentColor,
                            isSelected: appState.selectedProjectID == project.id,
                            count: incompleteCount(for: project.id)
                        ) {
                            appState.selectProject(project.id)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Project Management")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                ScrollView(showsIndicators: true) {
                    VStack(spacing: 8) {
                        ForEach(appState.projects.sorted(by: { $0.sortOrder < $1.sortOrder })) { project in
                            editableProjectRow(project)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: 170)
            }

            HStack(spacing: 10) {
                TextField("プロジェクトを追加", text: $newProjectName)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button("追加") {
                    submitProject()
                }
                .buttonStyle(AccentCapsuleButtonStyle())
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func projectFilterChip(title: String, color: Color, isSelected: Bool, count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(color)
                        .frame(width: 8, height: 8)

                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                }

                Spacer()

                Text("\(count)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background((isSelected ? Color.black.opacity(0.18) : Color.white.opacity(0.06)), in: Capsule())
            }
            .frame(minWidth: 92, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? color.opacity(0.24) : Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isSelected ? color.opacity(0.8) : Color.white.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func editableProjectRow(_ project: ProjectPreset) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(project.color.accentColor)
                        .frame(width: 8, height: 8)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            appState.cycleProjectColor(project.id)
                        }

                    if editingProjectID == project.id {
                        TextField("プロジェクト名", text: $editingProjectName)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, weight: .semibold))
                            .focused($focusedProjectID, equals: project.id)
                            .onSubmit {
                                commitProjectRename(project.id)
                            }
                    } else {
                        Text(project.name)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    beginProjectRename(project)
                }

                Spacer()

                Text("\(incompleteCount(for: project.id))")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.06), in: Capsule())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(appState.selectedProjectID == project.id ? project.color.accentColor.opacity(0.2) : Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(appState.selectedProjectID == project.id ? project.color.accentColor.opacity(0.8) : Color.white.opacity(0.08), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onTapGesture {
                if editingProjectID != project.id {
                    appState.selectProject(project.id)
                }
            }
            .contextMenu {
                Button("削除", role: .destructive) {
                    pendingDeleteProject = project
                }
            }

            HStack(spacing: 8) {
                if editingProjectID == project.id {
                    Button("保存") {
                        commitProjectRename(project.id)
                    }
                    .buttonStyle(AccentCapsuleButtonStyle())

                    Button("取消") {
                        cancelProjectRename()
                    }
                    .buttonStyle(SecondaryCapsuleButtonStyle())
                }

                Spacer()
            }
        }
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

    private func pomodoroTaskMenu(title: String) -> some View {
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
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .disabled(appState.pomodoroCandidateTasks.isEmpty)
        .opacity(appState.pomodoroCandidateTasks.isEmpty ? 0.45 : 1)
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

        return project.name
    }

    private func submitProject() {
        appState.addProject(name: newProjectName)
        newProjectName = ""
    }

    private func beginProjectRename(_ project: ProjectPreset) {
        editingProjectID = project.id
        editingProjectName = project.name
        focusedProjectID = project.id
    }

    private func cancelProjectRename() {
        editingProjectID = nil
        editingProjectName = ""
        focusedProjectID = nil
    }

    private func commitProjectRename(_ projectID: UUID) {
        appState.renameProject(projectID, name: editingProjectName)
        cancelProjectRename()
    }
}
