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
    @State private var chipOrderSnapshot: [UUID] = []
    @FocusState private var isQuickAddFocused: Bool

    let onClose: () -> Void
    let onQuit: () -> Void

    private static let chipFadeWidth: CGFloat = 24

    private var canSubmitTask: Bool {
        !newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 12) {
            header

            if let saveFailureMessage = appState.saveFailureMessage {
                saveFailureBanner(saveFailureMessage)
            }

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
        // 標準の半透明素材だと後ろのウィンドウの文字が薄いカード越しに読めてしまう
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) {
            if let deletion = appState.undoableDeletion {
                UndoToast(deletion: deletion) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        appState.undoDeletion()
                    }
                }
                .padding(.bottom, 20)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: appState.undoableDeletion)
        .onAppear {
            syncProjectSelectionWithFilter(force: true)
            refreshChipOrder()
        }
        .onChange(of: appState.selectedProjectID) { _, _ in
            syncProjectSelectionWithFilter()
        }
        // 前日に作られた初期値のまま期限をオンにすると、過去の日付が入ってしまう
        .onChange(of: hasDueDate) { _, isOn in
            guard isOn, dueDate < Calendar.current.startOfDay(for: Date()) else { return }
            dueDate = Date()
        }
        .onChange(of: popoverUIState.isPopoverOpen) { _, isOpen in
            isQuickAddFocused = isOpen
            if isOpen {
                refreshChipOrder()
            }
        }
        .onChange(of: appState.projects) { _, projects in
            guard let selectedID = newTaskProjectID,
                  projects.contains(where: { $0.id == selectedID }) == false else { return }
            projectSelectionOverridden = false
            syncProjectSelectionWithFilter(force: true)
        }
        .sheet(isPresented: $isShowingSettings) {
            TasktipSettingsView()
                .environmentObject(appState)
                .environmentObject(popoverUIState)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Tasktip")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .help(popoverUIState.isHotKeyRegistered ? "\(popoverUIState.hotKeyName) で開閉できます" : "Tasktip")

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
            .labelStyledMenu()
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

    private func saveFailureBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.red)

            Text("変更を保存できていません。空き容量や保存先の権限を確認してください。次の変更時にもう一度保存します")
                .font(.system(size: 12, weight: .medium))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .help(message)
        .accessibilityElement(children: .combine)
    }

    // ポップオーバー表示中はチップ順を固定し、最近使った順は次回オープン時に反映する
    // （送信のたびに並び替わるとカーソル位置のチップが入れ替わってしまうため）
    private var displayedQuickAddProjects: [ProjectPreset] {
        let current = appState.quickAddProjects
        guard !chipOrderSnapshot.isEmpty else { return current }

        var indexByID: [UUID: Int] = [:]
        for (index, id) in chipOrderSnapshot.enumerated() {
            indexByID[id] = index
        }

        let known = current
            .filter { indexByID[$0.id] != nil }
            .sorted { indexByID[$0.id]! < indexByID[$1.id]! }
        let fresh = current.filter { indexByID[$0.id] == nil }
        return known + fresh
    }

    private func refreshChipOrder() {
        chipOrderSnapshot = appState.quickAddProjects.map(\.id)
    }

    private var quickAddBar: some View {
        let archivedProjects = appState.archivedProjects

        return VStack(alignment: .leading, spacing: 10) {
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
                Text("追加先")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .fixedSize()

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        quickAddProjectChip(
                            title: "未分類",
                            color: .secondary,
                            isSelected: newTaskProjectID == nil
                        ) {
                            selectProjectForQuickAdd(nil)
                        }

                        ForEach(displayedQuickAddProjects) { project in
                            quickAddProjectChip(
                                title: project.name,
                                color: project.color.accentColor,
                                isSelected: newTaskProjectID == project.id
                            ) {
                                selectProjectForQuickAdd(project.id)
                            }
                        }

                        if !archivedProjects.isEmpty {
                            archivedProjectChip(archivedProjects)
                        }
                    }
                    .padding(.vertical, 1)
                    // 末尾まで送ったときに最後のチップがぼかしに掛からない余白
                    .padding(.trailing, Self.chipFadeWidth)
                }
                .mask(
                    HStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: Self.chipFadeWidth)
                    }
                )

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

    private func archivedProjectChip(_ archivedProjects: [ProjectPreset]) -> some View {
        let selectedArchived = archivedProjects.first(where: { $0.id == newTaskProjectID })

        return Menu {
            ForEach(archivedProjects) { project in
                Button {
                    selectProjectForQuickAdd(project.id)
                } label: {
                    if project.id == newTaskProjectID {
                        Label(project.name, systemImage: "checkmark")
                    } else {
                        Text(project.name)
                    }
                }
            }
        } label: {
            projectChipLabel(
                icon: "archivebox",
                title: selectedArchived?.name ?? "アーカイブ",
                selectionTint: selectedArchived?.color.accentColor,
                showsChevron: true
            )
        }
        .labelStyledMenu()
        .fixedSize()
        .accessibilityLabel("アーカイブ済みプロジェクトを追加先に選択")
        .help("アーカイブ済みプロジェクトに追加")
    }

    private func quickAddProjectChip(
        title: String,
        color: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            projectChipLabel(dotColor: color, title: title, selectionTint: isSelected ? color : nil)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("追加先プロジェクト: \(title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // クイック追加チップの共通ラベル。selectionTintがnilなら未選択の見た目
    private func projectChipLabel(
        icon: String? = nil,
        dotColor: Color? = nil,
        title: String,
        selectionTint: Color?,
        showsChevron: Bool = false
    ) -> some View {
        HStack(spacing: 6) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
            }

            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
            }

            Text(title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)

            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .opacity(0.7)
            }
        }
        .foregroundStyle(selectionTint == nil ? Color.secondary : Color.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(selectionTint.map { $0.opacity(0.18) } ?? Theme.controlFill)
        )
        .overlay(
            Capsule()
                .stroke(selectionTint.map { $0.opacity(0.6) } ?? Color.clear, lineWidth: 1)
        )
    }
}

// 削除直後だけ出す取り消し。猶予が切れるかポップオーバーを閉じると消える
private struct UndoToast: View {
    let deletion: UndoableDeletion
    let onUndo: () -> Void

    private var message: String {
        guard let first = deletion.tasks.first else { return "削除しました" }
        if deletion.tasks.count == 1 {
            return "「\(first.title.ellipsized(maxCharacters: 18))」を削除しました"
        }
        return "\(deletion.tasks.count) 件を削除しました"
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trash")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            Text(message)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)

            Button("元に戻す", action: onUndo)
                .buttonStyle(CapsuleButtonStyle(prominence: .primary))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Theme.cardStroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }
}
