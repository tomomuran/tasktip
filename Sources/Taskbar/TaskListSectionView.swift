import SwiftUI

struct TaskListSectionView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var popoverUIState: PopoverUIState
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    // 完了リストは開くたびに畳んだ状態から始める（見たいのは未完了のため）
    @State private var isCompletedExpanded = false
    @State private var showsOlderCompleted = false

    var body: some View {
        let incompleteRows = appState.incompleteVisibleTasks.map { TaskRowReference(task: $0, section: .incomplete) }
        let recentCompleted = appState.recentCompletedVisibleTasks
        let olderCompleted = appState.olderCompletedVisibleTasks
        let completedCount = recentCompleted.count + olderCompleted.count
        let completedRows = expandedCompletedTasks(recent: recentCompleted, older: olderCompleted)
            .map { TaskRowReference(task: $0, section: .completed) }
        let animationFingerprint = incompleteRows.map(\.id) + completedRows.map(\.id)
        let selectedProject = appState.projects.first { $0.id == appState.selectedProjectID }

        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(title: "タスク", count: incompleteRows.count)

            if let selectedProject {
                activeFilter(project: selectedProject)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            ScrollView {
                LazyVStack(spacing: 8) {
                    if incompleteRows.isEmpty {
                        emptyState(selectedProject: selectedProject)
                    } else {
                        ForEach(incompleteRows) { row in
                            TaskRowView(task: row.task, section: row.section)
                                .transition(.opacity)
                        }
                    }

                    if completedCount > 0 {
                        completedHeader(count: completedCount)
                            .padding(.top, 12)

                        ForEach(completedRows) { row in
                            TaskRowView(task: row.task, section: row.section)
                                .transition(.opacity)
                        }

                        if isCompletedExpanded, !showsOlderCompleted, !olderCompleted.isEmpty {
                            olderCompletedButton(count: olderCompleted.count)
                        }
                    }
                }
                .padding(.bottom, 8)
                .animation(listAnimation, value: animationFingerprint)
            }
        }
        .padding(16)
        .cardSurface()
        .animation(filterAnimation, value: appState.selectedProjectID)
        .onChange(of: popoverUIState.isPopoverOpen) { _, isOpen in
            guard !isOpen else { return }
            isCompletedExpanded = false
            showsOlderCompleted = false
        }
    }

    private var listAnimation: Animation? {
        accessibilityReduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85)
    }

    private var filterAnimation: Animation? {
        accessibilityReduceMotion ? nil : .easeOut(duration: 0.18)
    }

    private func expandedCompletedTasks(recent: [TaskItem], older: [TaskItem]) -> [TaskItem] {
        guard isCompletedExpanded else { return [] }
        return showsOlderCompleted ? recent + older : recent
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

    private func activeFilter(project: ProjectPreset) -> some View {
        HoverReader { isHovering in
            Button {
                appState.selectProject(nil)
            } label: {
                HStack(spacing: 7) {
                    Text("絞り込み中")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Circle()
                        .fill(project.color.accentColor)
                        .frame(width: 7, height: 7)

                    Text(project.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    Text("すべて表示")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(isHovering ? Theme.hoverFill : Theme.controlFill)
                )
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(project.name)で絞り込み中。すべてのタスクを表示")
            .help("プロジェクトの絞り込みを解除")
        }
    }

    private func completedHeader(count: Int) -> some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    isCompletedExpanded.toggle()
                    if !isCompletedExpanded {
                        showsOlderCompleted = false
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isCompletedExpanded ? 90 : 0))

                    Text("完了")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Text("\(count)")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isCompletedExpanded ? "完了タスクを折りたたむ" : "完了タスク \(count) 件を開く")

            if appState.completedTodayVisibleCount > 0 {
                PillLabel(title: "今日 \(appState.completedTodayVisibleCount)", tint: Theme.accent)
            }

            Spacer()

            if isCompletedExpanded {
                Button("すべて削除") {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        appState.deleteCompletedVisibleTasks()
                    }
                }
                .buttonStyle(CapsuleButtonStyle())
                .help("このフィルタの完了タスクをすべて削除（取り消せます）")
            }
        }
    }

    private func olderCompletedButton(count: Int) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.18)) {
                showsOlderCompleted = true
            }
        } label: {
            Text("7日より前の完了 \(count) 件を表示")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func emptyState(selectedProject: ProjectPreset?) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)

            Text(emptyStateTitle(selectedProject: selectedProject))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if selectedProject == nil {
                Text("上の入力欄からEnterですぐに追加できます")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
            } else {
                Button("すべてのタスクを表示") {
                    appState.selectProject(nil)
                }
                .buttonStyle(CapsuleButtonStyle())
                .accessibilityLabel("絞り込みを解除して、すべてのタスクを表示")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }

    private func emptyStateTitle(selectedProject: ProjectPreset?) -> String {
        guard let selectedProject else { return "未完了タスクはありません" }
        return "「\(selectedProject.name)」に未完了タスクはありません"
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
    @EnvironmentObject private var popoverUIState: PopoverUIState
    @State private var isHovering = false
    @State private var draftTitle = ""
    @FocusState private var isTitleFocused: Bool
    // 削除でストアから消えた後も exit transition 中は描画が続くため、
    // 親から受け取ったスナップショットで表示する（appState を都度引くと EmptyView に潰れる）
    let task: TaskItem
    let section: TaskSection

    var body: some View {
        let isTimerTask = appState.pomodoro.activeTaskID == task.id && appState.pomodoro.phase != .idle
        // ピン留め中と計測中の行は、外す手段が隠れないよう常にボタンを出しておく
        let actionsVisible = isHovering || isTimerTask || (task.isActive && !task.isCompleted)

        HStack(alignment: .center, spacing: 10) {
            checkButton

            VStack(alignment: .leading, spacing: 6) {
                // 入力中は下書きに持ち、確定時だけ保存する。空欄で確定したら元の名前に戻す
                TextField("タスク名", text: $draftTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium))
                    .strikethrough(task.isCompleted)
                    .foregroundStyle(task.isCompleted ? .secondary : .primary)
                    .focused($isTitleFocused)
                    .onSubmit(commitTitle)
                    .onAppear { draftTitle = task.title }
                    .onDisappear(perform: commitTitle)
                    .onChange(of: draftTitle) { _, newDraft in
                        guard isTitleFocused else { return }
                        popoverUIState.pendingTitleEdit = (task.id, newDraft)
                    }
                    .onChange(of: task.title) { _, newTitle in
                        guard !isTitleFocused else { return }
                        draftTitle = newTitle
                    }
                    .onChange(of: isTitleFocused) { _, isFocused in
                        guard !isFocused else { return }
                        commitTitle()
                    }
                    .onChange(of: popoverUIState.isPopoverOpen) { _, isOpen in
                        guard !isOpen else { return }
                        commitTitle()
                    }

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
                .stroke(Theme.cardStroke, lineWidth: 1)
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

    private func commitTitle() {
        if popoverUIState.pendingTitleEdit?.taskID == task.id {
            popoverUIState.pendingTitleEdit = nil
        }
        let storedTitle = appState.task(for: task.id)?.title ?? task.title
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            draftTitle = storedTitle
            return
        }
        appState.updateTaskTitle(task.id, title: trimmed)
        draftTitle = trimmed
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
            // 期限なしは情報がないため、ホバー中だけ設定の入口として出す
            dueDateMenu
                .opacity(task.dueDate != nil || isHovering ? 1 : 0)
                .allowsHitTesting(task.dueDate != nil || isHovering)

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
        .labelStyledMenu()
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
        .labelStyledMenu()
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
            return Theme.accent.opacity(isHovering ? 0.11 : 0.07)
        }

        return Color.primary.opacity(isHovering ? 0.07 : 0.04)
    }
}
