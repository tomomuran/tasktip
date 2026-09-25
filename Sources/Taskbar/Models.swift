import AppKit
import Foundation
import SwiftUI

// rawValue は保存データのキー。並びは色メニューの表示順
enum ProjectColorToken: String, Codable, CaseIterable {
    case red
    case orange
    case yellow
    case green
    case teal
    case blue
    case indigo
    case purple
    case pink
    case brown
    case slate

    var accentColor: Color {
        Color(nsColor: nsColor)
    }

    var nsColor: NSColor {
        switch self {
        case .red:
            return .systemRed
        case .orange:
            return .systemOrange
        case .yellow:
            return .systemYellow
        case .green:
            return .systemGreen
        case .teal:
            return .systemTeal
        case .blue:
            return .systemBlue
        case .indigo:
            return .systemIndigo
        case .purple:
            return .systemPurple
        case .pink:
            return .systemPink
        case .brown:
            return .systemBrown
        case .slate:
            return .systemGray
        }
    }

    var displayName: String {
        switch self {
        case .red:
            return "レッド"
        case .orange:
            return "オレンジ"
        case .yellow:
            return "イエロー"
        case .green:
            return "グリーン"
        case .teal:
            return "ティール"
        case .blue:
            return "ブルー"
        case .indigo:
            return "インディゴ"
        case .purple:
            return "パープル"
        case .pink:
            return "ピンク"
        case .brown:
            return "ブラウン"
        case .slate:
            return "スレート"
        }
    }

    // 使用数が最も少ない色を選ぶ。同数なら割当順で決める
    private static let assignmentOrder: [ProjectColorToken] = [
        .blue, .green, .orange, .purple, .pink, .teal, .red, .indigo, .yellow, .brown, .slate,
    ]

    static func leastUsed(in usedColors: [ProjectColorToken]) -> ProjectColorToken {
        var usage: [ProjectColorToken: Int] = [:]
        for color in usedColors {
            usage[color, default: 0] += 1
        }
        return assignmentOrder.min { usage[$0, default: 0] < usage[$1, default: 0] } ?? .blue
    }
}

struct ProjectPreset: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var color: ProjectColorToken
    var sortOrder: Int
    var archivedAt: Date?

    var isArchived: Bool {
        archivedAt != nil
    }
}

struct TaskItem: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var isCompleted: Bool
    var isActive: Bool
    var projectID: UUID?
    var dueDate: Date?
    var createdAt: Date
    var completedAt: Date?
    var sortOrder: Int

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case isCompleted
        case isActive
        case projectID
        case dueDate
        case createdAt
        case completedAt
        case sortOrder
    }

    init(
        id: UUID,
        title: String,
        isCompleted: Bool,
        isActive: Bool,
        projectID: UUID?,
        dueDate: Date?,
        createdAt: Date,
        completedAt: Date?,
        sortOrder: Int
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.isActive = isActive
        self.projectID = projectID
        self.dueDate = dueDate
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.sortOrder = sortOrder
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        isCompleted = try container.decode(Bool.self, forKey: .isCompleted)
        isActive = try container.decodeIfPresent(Bool.self, forKey: .isActive) ?? false
        projectID = try container.decodeIfPresent(UUID.self, forKey: .projectID)
        dueDate = try container.decodeIfPresent(Date.self, forKey: .dueDate)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        sortOrder = try container.decode(Int.self, forKey: .sortOrder)
    }
}

enum PomodoroPhase: String, Codable {
    case idle
    case focus
    case breakPhase = "break"

    var title: String {
        switch self {
        case .idle:
            return "待機中"
        case .focus:
            return "集中"
        case .breakPhase:
            return "休憩"
        }
    }
}

struct PomodoroState: Codable {
    static let focusDuration = 25 * 60
    static let breakDuration = 5 * 60

    var phase: PomodoroPhase
    var isRunning: Bool
    var remainingSeconds: Int
    var endDate: Date?
    var activeTaskID: UUID?

    static var idle: PomodoroState {
        PomodoroState(
            phase: .idle,
            isRunning: false,
            remainingSeconds: Self.focusDuration,
            endDate: nil,
            activeTaskID: nil
        )
    }
}

struct PersistedAppState: Codable {
    var projects: [ProjectPreset]
    var tasks: [TaskItem]
    var selectedProjectID: UUID?
    var pomodoro: PomodoroState
}

extension Int {
    var mmssString: String {
        let minutes = self / 60
        let seconds = self % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

enum DueUrgency {
    case none
    case dueToday
    case overdue
}

extension TaskItem {
    func dueDateLabel(referenceDate: Date = .now) -> String {
        guard let dueDate else { return "期限なし" }

        let calendar = Calendar.current
        if calendar.isDate(dueDate, inSameDayAs: referenceDate) {
            return "今日"
        }

        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: referenceDate),
           calendar.isDate(dueDate, inSameDayAs: tomorrow) {
            return "明日"
        }

        return dueDate.formatted(.dateTime.month(.abbreviated).day())
    }

    func dueUrgency(referenceDate: Date = .now) -> DueUrgency {
        guard let dueDate else { return .none }

        let calendar = Calendar.current
        if calendar.startOfDay(for: dueDate) < calendar.startOfDay(for: referenceDate) {
            return .overdue
        }

        if calendar.isDate(dueDate, inSameDayAs: referenceDate) {
            return .dueToday
        }

        return .none
    }

    func dueDateColor(referenceDate: Date = .now) -> Color {
        switch dueUrgency(referenceDate: referenceDate) {
        case .overdue:
            return .red
        case .dueToday:
            return .orange
        case .none:
            return .secondary
        }
    }
}

extension PomodoroPhase {
    var totalSeconds: Int {
        self == .breakPhase ? PomodoroState.breakDuration : PomodoroState.focusDuration
    }
}

extension String {
    // メニューバーとトーストで共用する末尾省略
    func ellipsized(maxCharacters: Int) -> String {
        guard count > maxCharacters else { return self }
        return String(prefix(maxCharacters - 1)) + "…"
    }
}
