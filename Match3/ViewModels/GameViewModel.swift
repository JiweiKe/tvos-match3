// 改动记录：2026-12-19 11:28 提示功能（找最佳可交换步、高亮两颗约3.5秒、无路提示重洗）
// 改动记录：2026-12-19 10:40 步数档位点选立即按新步数重开并提示；开局读取已记住档位
// 改动记录：2026-12-19 最高分记录（按步数档位分别记，UserDefaults 持久，破纪录结算提示）
// 改动记录：2026-12-19 总步数可调（20/30/40/50/无限，0=无限，下局生效）
// 改动记录：2026-12-18 死局检查统一入口（消除结算后+无效交换换回后都查 hasPossibleMove，无路保留原棋子洗牌重排并提示，不扣步数）
// 改动记录：2026-12-18 新建游戏逻辑（8x8 交换/三消/下落补充/连锁/计分/30 步）
// 改动记录：2026-12-18 接入合成声效（选中/交换/消除/无效/结束）
// 改动记录：2026-12-18 消除动画阶段（放大淡出+粒子迸溅约0.28s再移除，连锁更夸张+横幅）；
//             交换/下落靠 matchedGeometry 跨格滑动，新棋子从上方滑入
import Foundation
import SwiftUI

/// 连锁横幅（棋盘中央浮现的「连锁 xN +分」），id 变化触发过渡动画。
struct ComboBanner: Identifiable, Equatable {
    let id = UUID()
    let combo: Int
    let gained: Int
}

@MainActor
final class GameViewModel: ObservableObject {
    static let size = 8
    static let maxMoves = 30
    /// 本局总步数，0=无限。
    @Published private(set) var totalMoves = GameViewModel.maxMoves
    var isInfinite: Bool { totalMoves == 0 }

    /// 棋盘 [行][列]；消除动画期间被消格为 nil，随后下落补充。
    @Published private(set) var board: [[Tile?]] = []
    @Published private(set) var score = 0
    @Published private(set) var movesLeft = GameViewModel.maxMoves
    @Published private(set) var selected: Position?
    @Published private(set) var isResolving = false
    @Published private(set) var message = "方向键移动，Select 选中，再选相邻棋子交换"
    /// 正在消除动画中的格子（放大淡出+粒子），动画结束才真正置 nil。
    @Published private(set) var clearing: Set<Position> = []
    /// 当前消除的连锁层数，层数越高动画越夸张。
    @Published private(set) var clearingCombo = 1
    /// 正在交换的两格（轻微放大，配合滑动）。
    @Published private(set) var swapping: Set<Position> = []
    @Published private(set) var comboBanner: ComboBanner?
    /// 提示高亮的两颗可交换棋子，约 3.5 秒后自动熄灭。
    @Published private(set) var hintPositions: Set<Position> = []
    private var hintClearTask: Task<Void, Never>?

    var isGameOver: Bool { !isInfinite && movesLeft <= 0 && !isResolving }
    /// 当前档位历史最高分（按步数档位分别记，0=无限单独一档）。
    @Published private(set) var bestScore = 0
    @Published private(set) var isNewRecord = false
    static func bestKey(totalMoves: Int) -> String { "match3Best_\(totalMoves)" }
    private func loadBest() {
        bestScore = UserDefaults.standard.integer(forKey: Self.bestKey(totalMoves: totalMoves))
        isNewRecord = false
    }
    /// 分数变化时实时更新最高分并持久化；超过旧纪录标记破纪录。
    private func recordScore() {
        guard score > bestScore else { return }
        if bestScore > 0 { isNewRecord = true }
        bestScore = score
        UserDefaults.standard.set(score, forKey: Self.bestKey(totalMoves: totalMoves))
    }

    init() {
        if UserDefaults.standard.object(forKey: "match3Steps") != nil {
            totalMoves = UserDefaults.standard.integer(forKey: "match3Steps")
            movesLeft = totalMoves
        }
        board = Self.makeBoard()
        loadBest()
    }

    /// 点选步数档位立即生效：按新步数重开一局并明确提示。
    /// 消除动画中不打断当前结算，只记选择并提示稍后重开生效。
    @discardableResult
    func applySteps(_ option: Int) -> Bool {
        guard !isResolving else {
            message = option == 0
                ? "已选无限步，消除结束后点「重新开始」生效"
                : "已选 \(option) 步，消除结束后点「重新开始」生效"
            return false
        }
        restart(totalMoves: option)
        message = option == 0 ? "已切换为无限步，新局开始" : "已切换为 \(option) 步，新局开始"
        return true
    }

    func restart(totalMoves: Int? = nil) {
        guard !isResolving else { return }
        if let totalMoves { self.totalMoves = totalMoves }
        clearing = []
        swapping = []
        comboBanner = nil
        clearHint()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            board = Self.makeBoard()
        }
        score = 0
        loadBest()
        movesLeft = self.totalMoves
        selected = nil
        message = isInfinite ? "新局开始：无限步，尽量多得分" : "新局开始：\(self.totalMoves) 步内尽量多得分"
    }

    /// Select 按下：第一次选中，第二次若相邻则交换，若不相邻则改选。
    func select(at position: Position) {
        guard !isResolving, !isGameOver else { return }
        clearHint()
        guard let first = selected else {
            SoundEngine.shared.select()
            selected = position
            message = "已选中，再选相邻棋子交换"
            return
        }
        if first == position {
            selected = nil
            message = "已取消选中"
        } else if first.isAdjacent(to: position) {
            selected = nil
            Task { await attemptSwap(first, position) }
        } else {
            SoundEngine.shared.select()
            selected = position
            message = "已改选，再选相邻棋子交换"
        }
    }

    // MARK: - 提示

    /// 找一步可交换消除的棋子并高亮两颗约 3.5 秒，返回第一颗位置
    /// （光标可落过去直接选中）；无路可走时提示并自动重洗，返回 nil。
    @discardableResult
    func showHint() -> Position? {
        guard !isResolving, !isGameOver else { return nil }
        guard let hint = Self.findHint(in: board) else {
            clearHint()
            message = "没有可走的步，棋盘将自动重洗"
            SoundEngine.shared.invalid()
            Task {
                try? await Task.sleep(nanoseconds: 900_000_000)
                checkDeadBoard()
            }
            return nil
        }
        SoundEngine.shared.select()
        selected = nil
        hintPositions = [hint.a, hint.b]
        let direction = hint.b.col > hint.a.col ? "向右" : "向下"
        message = "提示：把发光的棋子\(direction)交换可消除 \(hint.matchedCount) 颗"
        hintClearTask?.cancel()
        hintClearTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            hintPositions = []
        }
        return hint.a
    }

    private func clearHint() {
        hintClearTask?.cancel()
        hintClearTask = nil
        hintPositions = []
    }

    // MARK: - 交换与连锁消除

    private func attemptSwap(_ a: Position, _ b: Position) async {
        clearHint()
        isResolving = true
        SoundEngine.shared.swap()
        swapping = [a, b]
        swapTiles(a, b)
        try? await Task.sleep(nanoseconds: 300_000_000)

        if Self.findMatches(in: board).isEmpty {
            SoundEngine.shared.invalid()
            swapTiles(a, b)
            try? await Task.sleep(nanoseconds: 300_000_000)
            swapping = []
            message = "这样换不能消除，已换回"
            isResolving = false
            checkDeadBoard()
            return
        }
        swapping = []

        if !isInfinite { movesLeft -= 1 }
        await resolveCascades()
        recordScore()
        isResolving = false

        if !isInfinite && movesLeft <= 0 {
            SoundEngine.shared.gameOver()
            message = isNewRecord ? "🎉 破纪录！最终得分 \(score)。选「再来一局」重开" : "步数用完，最终得分 \(score)。选「再来一局」重开"
        } else if !checkDeadBoard() {
            message = "方向键移动，Select 选中，再选相邻棋子交换"
        }
    }

    /// 死局检测：无任何可消除交换时自动重洗（保留原棋子种类洗牌重排，
    /// 保证无现成匹配且有路可走）并提示，不扣步数。返回是否重洗了。
    @discardableResult
    private func checkDeadBoard() -> Bool {
        guard isInfinite || movesLeft > 0, !Self.hasPossibleMove(in: board) else { return false }
        SoundEngine.shared.pop(combo: 1)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            board = Self.reshuffled(board)
        }
        selected = nil
        message = "无路可走，棋盘已自动重洗（不扣步数）"
        return true
    }

    /// 把现有棋子洗牌重排，直到无现成三连且至少有一步可走；
    /// 多次洗不出（极罕见）则生成新棋盘兜底。
    static func reshuffled(_ grid: [[Tile?]]) -> [[Tile?]] {
        let kinds = grid.flatMap { $0 }.compactMap { $0?.kind }
        guard kinds.count == size * size else { return makeBoard() }
        for _ in 0..<200 {
            var shuffled = kinds.shuffled()
            var next: [[Tile?]] = []
            for _ in 0..<size {
                next.append((0..<size).map { _ in Tile(kind: shuffled.removeLast()) })
            }
            if findMatches(in: next).isEmpty, hasPossibleMove(in: next) {
                return next
            }
        }
        return makeBoard()
    }

    /// 把同时消除的格子按相邻关系分组（不相邻=不同组，逐组升档计分）。
    static func connectedGroups(_ matched: Set<Position>) -> [Set<Position>] {
        var remaining = matched
        var groups: [Set<Position>] = []
        while let seed = remaining.first {
            var group: Set<Position> = []
            var stack = [seed]
            remaining.remove(seed)
            while let pos = stack.popLast() {
                group.insert(pos)
                for next in [Position(row: pos.row - 1, col: pos.col),
                             Position(row: pos.row + 1, col: pos.col),
                             Position(row: pos.row, col: pos.col - 1),
                             Position(row: pos.row, col: pos.col + 1)]
                where remaining.contains(next) {
                    remaining.remove(next)
                    stack.append(next)
                }
            }
            groups.append(group)
        }
        return groups.sorted { $0.count > $1.count }
    }

    /// 反复消除→下落补充，直到没有新匹配；一次移动多次消除逐档加分：
    /// 第1次消除每颗10分（3颗=30），第2次每颗20分（3颗=60），第3次每颗30分（3颗=90）递进；
    /// 同一轮同时消除的多组也逐组升档（2026-12-23 用户要求）。
    private func resolveCascades() async {
        var combo = 1
        while true {
            let matched = Self.findMatches(in: board)
            if matched.isEmpty { break }

            SoundEngine.shared.pop(combo: combo)
            // 同轮多组逐组升档：第 g 组倍率 = combo + g。
            let groups = Self.connectedGroups(matched)
            let gained = groups.enumerated().reduce(0) { sum, pair in
                sum + pair.element.count * 10 * (combo + pair.offset)
            }
            combo += max(groups.count - 1, 0)
            score += gained
            message = combo > 1
                ? "连锁 x\(combo)！消除 \(matched.count) 颗，+\(gained) 分"
                : "消除 \(matched.count) 颗，+\(gained) 分"

            // 消除动画阶段：棋子先放大+淡出+粒子迸溅（连锁越高越夸张、
            // 时长略长），约 0.28s 后才真正移除。
            clearingCombo = combo
            let clearDuration = 0.28 + Double(min(combo - 1, 2)) * 0.05
            withAnimation(.spring(response: 0.32, dampingFraction: 0.7)) {
                comboBanner = ComboBanner(combo: combo, gained: gained)
            }
            withAnimation(.easeOut(duration: clearDuration)) {
                clearing = matched
            }
            try? await Task.sleep(nanoseconds: UInt64(clearDuration * 1_000_000_000) + 40_000_000)

            withAnimation(.easeIn(duration: 0.12)) {
                for pos in matched {
                    board[pos.row][pos.col] = nil
                }
                clearing = []
            }
            try? await Task.sleep(nanoseconds: 140_000_000)

            // 下落补充：幸存棋子靠 matchedGeometry 平滑滑到新格，
            // 新棋子从上方滑入，弹簧带一点回弹。
            withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
                applyGravityAndRefill()
            }
            try? await Task.sleep(nanoseconds: 440_000_000)
            combo += 1
        }
        withAnimation(.easeOut(duration: 0.25)) {
            comboBanner = nil
        }
    }

    private func swapTiles(_ a: Position, _ b: Position) {
        // 两颗棋子靠 matchedGeometry 在两格之间平滑滑动互换。
        withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
            let tmp = board[a.row][a.col]
            board[a.row][a.col] = board[b.row][b.col]
            board[b.row][b.col] = tmp
        }
    }

    /// 每列非空棋子沉底，顶部空位随机补新棋子。
    private func applyGravityAndRefill() {
        for col in 0..<Self.size {
            var survivors: [Tile] = []
            for row in stride(from: Self.size - 1, through: 0, by: -1) {
                if let tile = board[row][col] {
                    survivors.append(tile)
                }
            }
            for row in stride(from: Self.size - 1, through: 0, by: -1) {
                let indexFromBottom = Self.size - 1 - row
                if indexFromBottom < survivors.count {
                    board[row][col] = survivors[indexFromBottom]
                } else {
                    board[row][col] = Tile(kind: .random)
                }
            }
        }
    }

    // MARK: - 棋盘生成与匹配判定（纯函数，便于单测）

    /// 生成无现成匹配、且至少有一步可走的初始棋盘。
    static func makeBoard() -> [[Tile?]] {
        while true {
            var grid: [[Tile?]] = Array(
                repeating: Array(repeating: nil, count: size),
                count: size
            )
            for row in 0..<size {
                for col in 0..<size {
                    var kind = TileKind.random
                    // 避开与左两颗/上两颗同色，避免开局自消。
                    while (col >= 2
                            && grid[row][col - 1]?.kind == kind
                            && grid[row][col - 2]?.kind == kind)
                        || (row >= 2
                            && grid[row - 1][col]?.kind == kind
                            && grid[row - 2][col]?.kind == kind) {
                        kind = .random
                    }
                    grid[row][col] = Tile(kind: kind)
                }
            }
            if hasPossibleMove(in: grid) {
                return grid
            }
        }
    }

    /// 找出所有横/竖三连及以上的位置。
    static func findMatches(in grid: [[Tile?]]) -> Set<Position> {
        var matched: Set<Position> = []

        // 横向
        for row in 0..<size {
            var col = 0
            while col < size {
                guard let kind = grid[row][col]?.kind else {
                    col += 1
                    continue
                }
                var end = col
                while end + 1 < size && grid[row][end + 1]?.kind == kind {
                    end += 1
                }
                if end - col + 1 >= 3 {
                    for c in col...end {
                        matched.insert(Position(row: row, col: c))
                    }
                }
                col = end + 1
            }
        }

        // 纵向
        for col in 0..<size {
            var row = 0
            while row < size {
                guard let kind = grid[row][col]?.kind else {
                    row += 1
                    continue
                }
                var end = row
                while end + 1 < size && grid[end + 1][col]?.kind == kind {
                    end += 1
                }
                if end - row + 1 >= 3 {
                    for r in row...end {
                        matched.insert(Position(row: r, col: col))
                    }
                }
                row = end + 1
            }
        }
        return matched
    }

    /// 提示用的一步：交换 a、b 可消除 matchedCount 颗。
    struct HintMove {
        let a: Position
        let b: Position
        let matchedCount: Int
    }

    /// 找最佳提示步：逐对试换右/下邻居，取消除颗数最多的一步
    /// （并列时随机选，避免每次提示同一处）；无路可走返回 nil。
    static func findHint(in grid: [[Tile?]]) -> HintMove? {
        var copy = grid
        var best: [HintMove] = []
        var bestCount = 0
        let directions = [(0, 1), (1, 0)]
        for row in 0..<size {
            for col in 0..<size {
                for (dr, dc) in directions {
                    let r2 = row + dr
                    let c2 = col + dc
                    guard r2 < size, c2 < size else { continue }
                    copy.swapAt(row, col, r2, c2)
                    let count = findMatches(in: copy).count
                    copy.swapAt(row, col, r2, c2)
                    guard count > 0 else { continue }
                    let move = HintMove(a: Position(row: row, col: col),
                                        b: Position(row: r2, col: c2),
                                        matchedCount: count)
                    if count > bestCount {
                        bestCount = count
                        best = [move]
                    } else if count == bestCount {
                        best.append(move)
                    }
                }
            }
        }
        return best.randomElement()
    }

    /// 是否存在一次交换能形成匹配（逐对试换右/下邻居）。
    static func hasPossibleMove(in grid: [[Tile?]]) -> Bool {
        var copy = grid
        let directions = [(0, 1), (1, 0)]
        for row in 0..<size {
            for col in 0..<size {
                for (dr, dc) in directions {
                    let r2 = row + dr
                    let c2 = col + dc
                    guard r2 < size, c2 < size else { continue }
                    copy.swapAt(row, col, r2, c2)
                    let found = !findMatches(in: copy).isEmpty
                    copy.swapAt(row, col, r2, c2)
                    if found { return true }
                }
            }
        }
        return false
    }
}

private extension Array where Element == [Tile?] {
    mutating func swapAt(_ r1: Int, _ c1: Int, _ r2: Int, _ c2: Int) {
        let tmp = self[r1][c1]
        self[r1][c1] = self[r2][c2]
        self[r2][c2] = tmp
    }
}
