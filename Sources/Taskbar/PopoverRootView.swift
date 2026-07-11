import SwiftUI

struct PopoverRootView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var popoverUIState: PopoverUIState
    @State private var newTaskTitle = ""
    @State private var hasDueDate = false
    @State private var dueDate = Date()
    @State private var newTaskProjectID: UUID?
    @State private var projectSelectionOverridden = false
    @State private var isShowingSettings = false
    @FocusState private var isQuickAddFocused: Bool

    let onClose: () -> Void
    let onQuit: () -> Void

    private var canSubmitTask: Bool {
        !newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 12) {
            header
            quickAddBar

            HStack(alignment: .top, spacing: 12) {
                TaskListSectionView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                SidebarPanelView()
                    .frame(width: 280, alignment: .topLeading)
            }
        }
        .padding(16)
        .frame(width: Theme.popoverContentSize.width, height: Theme.popoverContentSize.height, alignment: .top)
        .onAppear {
            syncProjectSelectionWithFilter(force: true)
        }
        .onChange(of: appState.selectedProjectID) { _, _ in
            syncProjectSelectionWithFilter()
        }
        .onChange(of: popoverUIState.isPopoverOpen) { _, isOpen in
            isQuickAddFocused = isOpen
        }
        .sheet(isPresented: $isShowingSettings) {
            TasktipSettingsView()
                .environmentObject(appState)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Tasktip")
                .font(.system(size: 16, weight: .bold, design: .rounded))

            Text("未完了 \(appState.incompleteVisibleTasks.count)")
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)

            if appState.overdueCount > 0 {
                PillLabel(
                    icon: "exclamationmark.circle.fill",
                    title: "期限超過 \(appState.overdueCount)",
                    tint: .red
                )
            }

            if appState.pomodoro.phase != .idle {
                PillLabel(
                    icon: appState.pomodoro.isRunning ? "timer" : "pause.fill",
                    title: "\(appState.pomodoroStatusTitle) \(appState.pomodoro.remainingSeconds.mmssString)",
                    tint: appState.pomodoro.phase == .focus ? Theme.accent : Theme.breakColor
                )
            }

            Spacer()

            Button {
                isShowingSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
            }
            .buttonStyle(IconButtonStyle())
            .accessibilityLabel("設定")
            .help("設定")

            Menu {
                Button("Tasktipを終了", action: onQuit)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .medium))
                    .modifier(IconHoverBackground())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("その他の操作")
            .help("その他")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(IconButtonStyle())
            .accessibilityLabel("閉じる")
            .help("閉じる")
        }
    }

    private var quickAddBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isQuickAddFocused ? Theme.accent : .secondary)

                TextField("タスクを追加（Enterで登録）", text: $newTaskTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium))
                    .focused($isQuickAddFocused)
                    .onSubmit(submitTask)
                    .frame(maxWidth: .infinity)

                Button("追加") {
                    submitTask()
                }
                .buttonStyle(CapsuleButtonStyle(prominence: .primary))
                .disabled(!canSubmitTask)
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

                        ForEach(appState.sortedProjects) { project in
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
                    .controlSize(.small)
                    .font(.system(size: 12, weight: .medium))

                if hasDueDate {
                    DatePicker("", selection: $dueDate, displayedComponents: .date)
                        .labelsHidden()
                        .datePickerStyle(.compact)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .cardSurface(
            cornerRadius: 14,
            strokeColor: isQuickAddFocused ? Theme.accent.opacity(0.45) : nil
        )
        .animation(.easeOut(duration: 0.15), value: isQuickAddFocused)
        .animation(.easeOut(duration: 0.15), value: hasDueDate)
    }

    private func submitTask() {
        var submitted = false
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            submitted = appState.addTask(
                title: newTaskTitle,
                dueDate: hasDueDate ? dueDate : nil,
                projectID: newTaskProjectID
            )
        }
        guard submitted else { return }

        newTaskTitle = ""
        hasDueDate = false
        dueDate = Date()
        projectSelectionOverridden = false
        syncProjectSelectionWithFilter(force: true)
        isQuickAddFocused = true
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
            }
            .foregroundStyle(isSelected ? .primary : .secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(isSelected ? color.opacity(0.18) : Theme.controlFill)
            )
            .overlay(
                Capsule()
                    .stroke(isSelected ? color.opacity(0.6) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("追加先プロジェクト: \(title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
