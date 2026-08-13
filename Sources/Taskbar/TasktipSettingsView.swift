import SwiftUI

struct TasktipSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var popoverUIState: PopoverUIState
    @State private var newProjectName = ""
    @State private var editingProjectID: UUID?
    @State private var editingProjectName = ""
    @State private var pendingDeleteProject: ProjectPreset?
    @FocusState private var focusedProjectID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    projectSection

                    if !appState.archivedProjects.isEmpty {
                        archivedSection
                    }

                    shortcutSection
                    timerSection
                }
                .padding(20)
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appState.projects)
            }
        }
        .frame(width: 520, height: 520)
        .background(Color(nsColor: .windowBackgroundColor))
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

    private var header: some View {
        HStack(spacing: 12) {
            Text("設定")
                .font(.system(size: 16, weight: .bold))

            Spacer()

            Button("完了") {
                dismiss()
            }
            .buttonStyle(CapsuleButtonStyle(prominence: .primary))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var projectSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("プロジェクト", subtitle: "表示範囲やタスク移動で使う分類を管理します")

            VStack(spacing: 6) {
                ForEach(appState.activeProjects) { project in
                    projectRow(project)
                }
            }

            HStack(spacing: 10) {
                TextField("プロジェクトを追加", text: $newProjectName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .onSubmit(submitProject)

                Button("追加") {
                    submitProject()
                }
                .buttonStyle(CapsuleButtonStyle(prominence: .primary))
                .disabled(newProjectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .cardSurface(cornerRadius: 14)
    }

    private var archivedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("アーカイブ済み", subtitle: "チップや一覧には表示されません。いつでも復元できます")

            VStack(spacing: 6) {
                ForEach(appState.archivedProjects) { project in
                    archivedRow(project)
                }
            }
        }
        .padding(16)
        .cardSurface(cornerRadius: 14)
    }

    private func archivedRow(_ project: ProjectPreset) -> some View {
        HStack(spacing: 10) {
            controlBox(systemName: "archivebox", fontSize: 11, width: 30)

            Text(project.name)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer()

            PillLabel(title: "\(incompleteCount(for: project.id))")

            Button("復元") {
                appState.restoreProject(project.id)
            }
            .buttonStyle(CapsuleButtonStyle())

            Button(role: .destructive) {
                pendingDeleteProject = project
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(IconButtonStyle(size: 26, isDestructive: true))
            .accessibilityLabel("プロジェクトを削除")
            .help("削除")
        }
        .modifier(SettingsRowSurface(strokeColor: Theme.cardStroke))
    }

    private func controlBox(systemName: String, fontSize: CGFloat = 13, width: CGFloat = 28) -> some View {
        Image(systemName: systemName)
            .font(.system(size: fontSize, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: width, height: 26)
            .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var shortcutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("キーボードショートカット", subtitle: "どのアプリからでも呼び出して、そのまま入力を始められます")

            HStack(spacing: 10) {
                Text("Tasktip を開く / 閉じる")
                    .font(.system(size: 13, weight: .medium))

                Spacer()

                Text(popoverUIState.hotKeyName)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Theme.cardStroke, lineWidth: 1)
                    )
                    .opacity(popoverUIState.isHotKeyRegistered ? 1 : 0.4)
            }
            .modifier(SettingsRowSurface(strokeColor: Theme.cardStroke))

            if !popoverUIState.isHotKeyRegistered {
                Label(
                    "他のアプリが同じキーを使っているため登録できませんでした。そのアプリ側の割り当てを解除すると有効になります。",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .cardSurface(cornerRadius: 14)
    }

    private var timerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("集中タイマー", subtitle: "現在は25分集中、5分休憩で動作します")

            HStack(spacing: 10) {
                timerValue(title: "集中", value: "25分")
                timerValue(title: "休憩", value: "5分")
            }
        }
        .padding(16)
        .cardSurface(cornerRadius: 14)
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)

            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
    }

    private func projectRow(_ project: ProjectPreset) -> some View {
        HStack(spacing: 10) {
            projectColorMenu(project)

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

            Spacer()

            PillLabel(title: "\(incompleteCount(for: project.id))")

            if editingProjectID == project.id {
                Button("保存") {
                    commitProjectRename(project.id)
                }
                .buttonStyle(CapsuleButtonStyle(prominence: .primary))

                Button("取消") {
                    cancelProjectRename()
                }
                .buttonStyle(CapsuleButtonStyle())
            } else {
                Menu {
                    Button("名前を変更") {
                        beginProjectRename(project)
                    }

                    Button("アーカイブ") {
                        appState.archiveProject(project.id)
                    }

                    Divider()

                    Button("削除", role: .destructive) {
                        pendingDeleteProject = project
                    }
                } label: {
                    controlBox(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("プロジェクト操作")
            }
        }
        .modifier(
            SettingsRowSurface(
                strokeColor: appState.selectedProjectID == project.id
                    ? project.color.accentColor.opacity(0.6)
                    : Theme.cardStroke
            )
        )
    }

    private func projectColorMenu(_ project: ProjectPreset) -> some View {
        Menu {
            ForEach(ProjectColorToken.allCases, id: \.self) { color in
                Button {
                    appState.updateProjectColor(project.id, color: color)
                } label: {
                    Label(color.displayName, systemImage: project.color == color ? "checkmark.circle.fill" : "circle.fill")
                }
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(project.color.accentColor)
                    .frame(width: 8, height: 8)

                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 30, height: 26)
            .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(project.color.accentColor.opacity(0.5), lineWidth: 1)
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("プロジェクト色")
        .accessibilityValue(project.color.displayName)
    }

    private func timerValue(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.insetFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func incompleteCount(for projectID: UUID) -> Int {
        appState.tasks.filter { task in
            guard task.isCompleted == false else { return false }
            return task.projectID == projectID
        }.count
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

private struct SettingsRowSurface: ViewModifier {
    let strokeColor: Color

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Theme.insetFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(strokeColor, lineWidth: 1)
            )
    }
}
