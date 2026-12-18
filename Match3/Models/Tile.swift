// 改动记录：2026-12-18 新建棋子模型（6 种颜色/符号、棋盘坐标）
// 改动记录：2026-12-18 卡通动物风：棋子改动物 emoji + 高光底色（狐狸/熊/青蛙/猫头鹰/猫/兔）
// 改动记录：2026-12-18 新增主题（动物/水果/蔬菜/海洋），emoji 与名称随主题切换
import SwiftUI

/// 棋盘坐标（行、列均从 0 开始）。
struct Position: Hashable {
    let row: Int
    let col: Int

    func isAdjacent(to other: Position) -> Bool {
        abs(row - other.row) + abs(col - other.col) == 1
    }
}


/// 棋子主题，侧栏可切换，UserDefaults 记住选择。
enum TileTheme: String, CaseIterable, Identifiable {
    case animals, fruits, vegetables, ocean
    var id: String { rawValue }
    var title: String {
        switch self {
        case .animals: return "🐾 动物"
        case .fruits: return "🍎 水果"
        case .vegetables: return "🥕 蔬菜"
        case .ocean: return "🐠 海洋"
        }
    }
    /// 每种棋子（按 TileKind 顺序）在本主题下的 emoji 与名称。
    func face(for kind: TileKind) -> (emoji: String, name: String) {
        let faces: [(String, String)]
        switch self {
        case .animals:
            faces = [("🦊","狐狸"),("🐻","熊"),("🐸","青蛙"),("🐱","猫"),("🦉","猫头鹰"),("🐰","兔子")]
        case .fruits:
            faces = [("🍎","苹果"),("🫐","蓝莓"),("🍐","梨"),("🍋","柠檬"),("🍇","葡萄"),("🍊","橙子")]
        case .vegetables:
            faces = [("🍅","番茄"),("🍆","茄子"),("🥦","西兰花"),("🌽","玉米"),("🧅","洋葱"),("🥕","胡萝卜")]
        case .ocean:
            faces = [("🦀","螃蟹"),("🐳","鲸鱼"),("🐢","海龟"),("⭐","海星"),("🐙","章鱼"),("🐠","热带鱼")]
        }
        return faces[kind.rawValue]
    }
}

/// 棋子种类：动物 emoji + 对应底色双重区分，色弱也能靠动物辨认。
enum TileKind: Int, CaseIterable {
    case red
    case blue
    case green
    case yellow
    case purple
    case orange

    /// 动物头像（参考图风格：狐狸/熊/青蛙/猫头鹰/猫/兔）。
    var emoji: String {
        switch self {
        case .red: return "🦊"
        case .blue: return "🐻"
        case .green: return "🐸"
        case .yellow: return "🐱"
        case .purple: return "🦉"
        case .orange: return "🐰"
        }
    }

    /// 底色深端（径向高光外圈）。
    var color: Color {
        switch self {
        case .red: return Color(red: 0.92, green: 0.26, blue: 0.21)
        case .blue: return Color(red: 0.10, green: 0.55, blue: 0.95)
        case .green: return Color(red: 0.16, green: 0.75, blue: 0.35)
        case .yellow: return Color(red: 0.98, green: 0.75, blue: 0.10)
        case .purple: return Color(red: 0.62, green: 0.30, blue: 0.95)
        case .orange: return Color(red: 0.98, green: 0.55, blue: 0.15)
        }
    }

    /// 底色亮端（径向高光中心，左上打光）。
    var lightColor: Color {
        switch self {
        case .red: return Color(red: 1.00, green: 0.62, blue: 0.52)
        case .blue: return Color(red: 0.55, green: 0.85, blue: 1.00)
        case .green: return Color(red: 0.62, green: 0.95, blue: 0.62)
        case .yellow: return Color(red: 1.00, green: 0.92, blue: 0.55)
        case .purple: return Color(red: 0.85, green: 0.65, blue: 1.00)
        case .orange: return Color(red: 1.00, green: 0.82, blue: 0.52)
        }
    }

    var displayName: String {
        switch self {
        case .red: return "狐狸"
        case .blue: return "熊"
        case .green: return "青蛙"
        case .yellow: return "猫"
        case .purple: return "猫头鹰"
        case .orange: return "兔子"
        }
    }

    static var random: TileKind {
        // allCases 非空，randomElement 必有值；兜底 .red 仅为满足编译器。
        allCases.randomElement() ?? .red
    }
}

/// 一颗棋子。id 唯一，消除/下落动画靠它追踪同一颗棋子。
struct Tile: Identifiable, Equatable {
    let id: UUID
    var kind: TileKind

    init(kind: TileKind) {
        self.id = UUID()
        self.kind = kind
    }
}
