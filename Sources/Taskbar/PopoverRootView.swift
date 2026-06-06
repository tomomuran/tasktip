import SwiftUI

struct PopoverRootView: View {
    @EnvironmentObject private var appState: AppState
    @State private var newTaskTitle = ""
    @State private var hasDueDate = false
    @State private var dueDate = Date()
    @State private var newTaskProjectID: UUID?
    @State private var projectSelectionOverridden = false
    @State private var isShowingSettings = false

    let onClose: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            header
            quickAddBar

            HStack(alignment: .top, spacing: 14) {
                TaskListSectionView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                SidebarPanelView()
                    .frame(width: 280, alignment: .topLeading)
            }
        }
        .padding(14)
        .frame(width: 860, height: 560, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.09, green: 0.10, blue: 0.14),
                            Color(red: 0.05, green: 0.06, blue: 0.09),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .onAppear {
            syncProjectSelectionWithFilter(force: true)
        }
        .onChange(of: appState.selectedProjectID) { _, _ in
            syncProjectSelectionWithFilter()
        }
        .sheet(isPresented: $isShowingSettings) {
            TasktipSettingsView()
                .environmentObject(appState)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Tasktip")
                .font(.system(size: 20, weight: .bold))

            summaryPill("未完了 \(appState.incompleteVisibleTasks.count)")
            summaryPill("期限超過 \(appState.overdueCount)")
            summaryPill("\(appState.pomodoroStatusTitle) \(appState.pomodoro.remainingSeconds.mmssString)")

            Spacer()

            Button {
                isShowingSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(IconCircleButtonStyle())
            .help("設定")

            Menu {
                Button("Tasktipを終了", action: onQuit)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .bold))
            }
            .menuStyle(.borderlessButton)
            .frame(width: 30, height: 30)
            .background(Color.white.opacity(0.05), in: Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.1), lineWidth: 1))
            .help("その他")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
            }
            .buttonStyle(IconCircleButtonStyle())
            .help("閉じる")
        }
    }

    private var quickAddBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField("タスクを追加", text: $newTaskTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium))
                    .frame(maxWidth: .infinity)

                Button("追加") {
                    submitTask()
                }
                .buttonStyle(AccentCapsuleButtonStyle())
            }

            HStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        quickAddProjectChip(
                            title: "未分類",
                            color: .secondary,
                            isSelected: newTaskProjectID == nil
                        ) {
                            selectProjectForQuickAdd(nil)
                        }

                        ForEach(appState.projects.sorted(by: { $0.sortOrder < $1.sortOrder })) { project in
                            quickAddProjectChip(
                                title: project.name,
                                color: project.color.accentColor,
                                isSelected: newTaskProjectID == project.id
                            ) {
                                selectProjectForQuickAdd(project.id)
                            }
                        }
                    }
                    .padding(.vertical, 1)
                }

                Spacer(minLength: 0)

                Toggle("期限", isOn: $hasDueDate)
                    .toggleStyle(.switch)
                    .font(.system(size: 12, weight: .medium))

                if hasDueDate {
                    DatePicker("", selection: $dueDate, displayedComponents: .date)
                        .labelsHidden()
                        .datePickerStyle(.compact)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func summaryPill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.08), in: Capsule())
    }

    private func submitTask() {
        appState.addTask(title: newTaskTitle, dueDate: hasDueDate ? dueDate : nil, projectID: newTaskProjectID)
        newTaskTitle = ""
        hasDueDate = false
        dueDate = Date()
        projectSelectionOverridden = false
        syncProjectSelectionWithFilter(force: true)
    }

    private func selectProjectForQuickAdd(_ projectID: UUID?) {
        newTaskProjectID = projectID
        projectSelectionOverridden = true
    }

    private func syncProjectSelectionWithFilter(force: Bool = false) {
        guard force || projectSelectionOverridden == false else { return }
        newTaskProjectID = appState.selectedProjectID
    }

    private func quickAddProjectChip(
        title: String,
        color: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)

                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                Capsule()
                    .fill(isSelected ? color.opacity(0.22) : Color.white.opacity(0.08))
            )
            .overlay(
                Capsule()
                    .stroke(isSelected ? color.opacity(0.85) : Color.white.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
