import SwiftUI

struct TasktipSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState
    @State private var newProjectName = ""
    @State private var editingProjectID: UUID?
    @State private var editingProjectName = ""
    @State private var pendingDeleteProject: ProjectPreset?
    @FocusState private var focusedProjectID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()
                .overlay(Color.white.opacity(0.08))

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    projectSection
                    timerSection
                }
                .padding(20)
            }
        }
        .frame(width: 520, height: 520)
        .background(Color(red: 0.07, green: 0.08, blue: 0.11))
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
                .font(.system(size: 18, weight: .bold))

            Spacer()

            Button("完了") {
                dismiss()
            }
            .buttonStyle(AccentCapsuleButtonStyle())
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private var projectSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("プロジェクト", subtitle: "表示範囲やタスク移動で使う分類を管理します")

            VStack(spacing: 8) {
                ForEach(appState.projects.sorted(by: { $0.sortOrder < $1.sortOrder })) { project in
                    projectRow(project)
                }
            }

            HStack(spacing: 10) {
                TextField("プロジェクトを追加", text: $newProjectName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                Button("追加") {
                    submitProject()
                }
                .buttonStyle(AccentCapsuleButtonStyle())
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)

            Text(subtitle)
                .font(.system(size: 11, weight: .medium))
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

            Text("\(incompleteCount(for: project.id))")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.06), in: Capsule())

            if editingProjectID == project.id {
                Button("保存") {
                    commitProjectRename(project.id)
                }
                .buttonStyle(AccentCapsuleButtonStyle())

                Button("取消") {
                    cancelProjectRename()
                }
                .buttonStyle(SecondaryCapsuleButtonStyle())
            } else {
                Menu {
                    Button("名前を変更") {
                        beginProjectRename(project)
                    }

                    Button("削除", role: .destructive) {
                        pendingDeleteProject = project
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 28, height: 26)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("プロジェクト操作")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(appState.selectedProjectID == project.id ? project.color.accentColor.opacity(0.75) : Color.white.opacity(0.06), lineWidth: 1)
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
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(project.color.accentColor.opacity(0.55), lineWidth: 1)
            )
        }
        .menuStyle(.borderlessButton)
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
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
