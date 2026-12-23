// 改动记录：2026-12-22 21:46 一次划动加速（用户明确要判断单次划动的速度和行程）：
//   pan 识别器挂到窗口上（不做覆盖层，build-26 覆盖层真机全部失灵/右划锁死已废），
//   位移按速度增益累计、灵敏度可调 1-5 档（2026-12-23 用户要求；build-30 太灵敏走一格都难，默认 3 档=320pt/格）（build-26 左划加速过大已调温和）；
//   pan 真正移动过光标才抑制 onMoveCommand，未移动不抑制、方向键照常。
// 改动记录：2026-12-19 11:45 侧栏底部说明缩短为一行完整显示，防截断「...」
// 改动记录：2026-12-19 11:31 得分卡改两行完整显示得分/最高，防大分数截断
// 改动记录：2026-12-19 11:28 侧栏「提示」按钮（与重开同行，遥控/手柄可达，点后光标落到提示棋子）
// 改动记录：2026-12-18 新建主界面（8x8 棋盘焦点引擎 + 计分/步数侧栏）
// 改动记录：2026-12-18 卡通动物风：蓝天渐变+云朵背景、深蓝棋盘底、侧栏白色圆角卡片
// 改动记录：2026-12-18 主题切换+静音开关；云朵裁剪防白色椭圆溢出到侧栏右侧
// 改动记录：2026-12-18 消除/交换/下落动画接线（matchedGeometry+连锁横幅）；焦点移动木琴声
// 改动记录：2026-12-18 背景音乐开关（与音效分开）；进游戏自动播、退后台暂停
// 改动记录：2026-12-18 焦点改单容器手动光标（全屏一个 Button 收 Select+onMoveCommand，格子/侧栏按钮不再各自 focusable，方向键只处理一次）
// 改动记录：2026-12-18 侧栏重排防溢出（主题2x2网格、字号缩小、提示限2行、重开按钮补样式与焦点）
// 改动记录：2026-12-18 焦点修复：统一 FocusTarget+onMoveCommand 手动导航（最右列右键进侧栏、侧栏左键回棋盘）；侧栏按钮深蓝底白字+焦点描边放大；游戏结束自动落焦再来一局
// 改动记录：2026-12-18 接入手柄（GamepadController 十字键/左摇杆/A 键映射到同一 move/activate；遥控器仍走 onMoveCommand）
// 改动记录：2026-12-18 修点击抖动（全屏按钮去系统按压缩放效果）
// 改动记录：2026-12-19 侧栏步数档位选择（20/30/40/50/无限，记住选择下局生效）
// 改动记录：2026-12-19 修手柄 A 键选中后立即取消（A 键同时触发系统 Button 动作与
//   GamepadController pressedChangedHandler 双路 activate，activate 入口加 300ms 防抖）
// 改动记录：2026-12-19 10:40 步数按钮完整显示（紧凑内边距防截断）+点选立即按新步数重开；
//   手柄方向与系统 onMoveCommand 双路去重，防光标乱走
import SwiftUI
import UIKit

/// 全屏统一焦点目标：棋盘格子与侧栏按钮共用一个 FocusState，
/// 方向键导航全部手动处理，避免焦点引擎把光标困在棋盘里出不去。
enum FocusTarget: Hashable {
    case board(Position)
    case restart
    case hint
    case theme(String)   // TileTheme.rawValue
    case steps(Int)      // 总步数档位，0=无限
    case sound
    case music
    case sensitivity(Int)  // 划动灵敏度档位 1-5
}

struct ContentView: View {
    @StateObject private var game = GameViewModel()
    @StateObject private var gamepad = GamepadController()
    @State private var cursor: FocusTarget = .board(Position(row: 3, col: 3))
    /// 离开棋盘前最后停留的格子，从侧栏按左键回到这里。
    @State private var lastBoardPosition = Position(row: 3, col: 3)
    @AppStorage("match3Theme") private var themeRaw = TileTheme.animals.rawValue
    @AppStorage("match3Steps") private var stepsChoice = 30
    /// 划动灵敏度 1（最钝）-5（最灵），默认 3。
    @AppStorage("match3Sensitivity") private var sensitivity = 3
    static let sensitivityCells: [CGFloat] = [640, 480, 320, 220, 160]
    static let stepOptions = [20, 30, 40, 50, 0]
    @State private var isMuted = SoundEngine.shared.isMuted
    @State private var isMusicOn = MusicEngine.shared.isEnabled
    @Environment(\.scenePhase) private var scenePhase
    /// 棋子跨格滑动（交换/下落）的 matchedGeometry 命名空间。
    @Namespace private var tileNamespace
    /// 开局自动落焦不发声，落焦稳定后再启用焦点声。
    @State private var focusSoundReady = false
    /// activate 防抖时间戳：手柄 A 键会双路触发（系统 Button + 手柄回调）。
    @State private var lastActivate = Date.distantPast
    /// 方向来源去重：手柄方向可能同时经系统 onMoveCommand 与 GameController 回调到达。
    @State private var lastMoveAt = Date.distantPast
    @State private var lastMoveDirection: MoveCommandDirection?
    @State private var lastMoveWasGamepad = false
    @State private var lastGamepadMoveAt = Date.distantPast
    /// 一次划动加速状态。
    @State private var panAccum = CGSize.zero
    @State private var panLastTranslation = CGSize.zero
    @State private var panOnBoard = false
    @State private var panMoved = false
    @State private var panSuppressUntil = Date.distantPast

    private var theme: TileTheme { TileTheme(rawValue: themeRaw) ?? .animals }

    var body: some View {
        Button { activate() } label: {
        ZStack {
            skyBackground
            HStack(alignment: .center, spacing: 64) {
                boardView
                sidePanel
            }
            .padding(56)
        }
        }
        .buttonStyle(NoPressEffectButtonStyle())
        .focusEffectDisabled()
        .background {
            // pan 识别器挂窗口，不拦截焦点/Select（覆盖层会吃掉全部输入，已废）。
            TouchPanAttach { state, translation, velocity in
                handlePan(state: state, translation: translation, velocity: velocity)
            }
        }
        .onMoveCommand { direction in move(direction, fromGamepad: false) }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true // 游戏全程防屏保
            // 初始焦点落在棋盘中心附近，遥控器方向键即可移动光标。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                focusSoundReady = true
            }
            MusicEngine.shared.start()
            // 手柄十字键/左摇杆/A 键与遥控器共用同一套光标逻辑。
            gamepad.onMove = { direction in move(direction, fromGamepad: true) }
            gamepad.onActivate = { activate() }
            gamepad.start()
        }
        .onChange(of: scenePhase) { _, phase in
            // 退到后台暂停音乐，回前台续播。
            if phase == .active {
                MusicEngine.shared.start()
            } else {
                MusicEngine.shared.pause()
            }
        }
        .onChange(of: cursor) { _, newValue in
            guard case .board(let position) = newValue else { return }
            lastBoardPosition = position
            // 焦点在棋盘上移动时轻响一声木琴音（音高随位置走五声音阶）。
            guard focusSoundReady, !game.isResolving else { return }
            SoundEngine.shared.focusMove(row: position.row, col: position.col)
        }
        .onChange(of: game.isGameOver) { _, over in
            // 步数用完（消除动画结束）后焦点自动落到「再来一局」。
            if over { cursor = .restart }
        }
    }

    // MARK: - 背景（蓝天 + 云朵）

    private var skyBackground: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.10, green: 0.65, blue: 0.98),
                         Color(red: 0.35, green: 0.85, blue: 1.00),
                         Color(red: 0.65, green: 0.95, blue: 1.00)],
                startPoint: .top,
                endPoint: .bottom
            )
            cloud(width: 340).offset(x: -640, y: -380)
            cloud(width: 200).offset(x: -760, y: 360)
        }
        .clipped()
        .ignoresSafeArea()
    }

    /// 三个椭圆拼一朵蓬松云。
    private func cloud(width: CGFloat) -> some View {
        ZStack {
            Ellipse().frame(width: width, height: width * 0.34)
            Ellipse().frame(width: width * 0.55, height: width * 0.42)
                .offset(x: -width * 0.18, y: -width * 0.10)
            Ellipse().frame(width: width * 0.45, height: width * 0.36)
                .offset(x: width * 0.22, y: -width * 0.07)
        }
        .foregroundStyle(.white.opacity(0.55))
        .blur(radius: 2)
    }

    // MARK: - 棋盘

    private var boardView: some View {
        VStack(spacing: 10) {
            ForEach(0..<GameViewModel.size, id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(0..<GameViewModel.size, id: \.self) { col in
                        cell(row: row, col: col)
                    }
                }
            }
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(Color(red: 0.04, green: 0.10, blue: 0.30).opacity(0.92))
                .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .strokeBorder(.white.opacity(0.35), lineWidth: 3)
        }
        .overlay {
            if let banner = game.comboBanner {
                comboBannerView(banner)
            }
        }
    }

    /// 消除时棋盘中央浮现的得分/连锁横幅，连锁越高字越大。
    private func comboBannerView(_ banner: ComboBanner) -> some View {
        Text(banner.combo > 1 ? "连锁 x\(banner.combo)  +\(banner.gained)" : "+\(banner.gained)")
            .font(.system(size: 54 + CGFloat(min(banner.combo - 1, 3)) * 14,
                          weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .shadow(color: Color(red: 0.95, green: 0.45, blue: 0.05).opacity(0.9),
                    radius: 10, y: 4)
            .padding(.horizontal, 44)
            .padding(.vertical, 18)
            .background(Color(red: 0.05, green: 0.20, blue: 0.45).opacity(0.55),
                        in: Capsule())
            .id(banner.id)
            .transition(.scale(scale: 0.5).combined(with: .opacity))
            .allowsHitTesting(false)
    }

    /// 每格是一个 Button：方向键由焦点引擎在格子间移动光标，
    /// Select 触发按钮即选中/交换。消除动画中禁用，避免误触。
    private func cell(row: Int, col: Int) -> some View {
        let position = Position(row: row, col: col)
        let tile = game.board[row][col]
        return TileView(tile: tile,
                     isSelected: game.selected == position,
                     theme: theme,
                     isClearing: game.clearing.contains(position),
                     clearingCombo: game.clearingCombo,
                     isSwapping: game.swapping.contains(position),
                     namespace: tileNamespace,
                     isCursor: cursor == .board(position),
                     isHinted: game.hintPositions.contains(position))
        .equatable()
        .accessibilityLabel(tile.map { "\(theme.face(for: $0.kind).name)，第\(row + 1)行第\(col + 1)列" }
                            ?? "空格")
    }

    // MARK: - 侧栏（白色圆角卡片）

    private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("🐾 消消乐")
                .font(.system(size: 52, weight: .heavy, design: .rounded))
                .foregroundStyle(Color(red: 0.05, green: 0.25, blue: 0.55))

            scoreCard
            statCard(title: "剩余步数", value: game.isInfinite ? "∞" : "\(game.movesLeft) / \(game.totalMoves)")

            Text(game.message)
                .font(.system(size: 27, weight: .medium))
                .foregroundStyle(Color(red: 0.10, green: 0.30, blue: 0.55))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 68, alignment: .topLeading)

            HStack(spacing: 14) {
                Text(game.isGameOver ? "再来一局" : "重新开始")
                    .font(.system(size: 34, weight: .bold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .modifier(SidebarButtonStyle(selected: true, focused: cursor == .restart))
                Text("💡 提示")
                    .font(.system(size: 34, weight: .bold))
                    .lineLimit(1)
                    .frame(width: 150)
                    .padding(.vertical, 8)
                    .modifier(SidebarButtonStyle(selected: !game.hintPositions.isEmpty,
                                                 focused: cursor == .hint,
                                                 horizontalPadding: 8))
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14),
                                GridItem(.flexible(), spacing: 14)], spacing: 14) {
                ForEach(TileTheme.allCases) { item in
                    Text(item.title)
                        .font(.system(size: 28, weight: theme == item ? .bold : .regular))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .modifier(SidebarButtonStyle(selected: theme == item, focused: cursor == .theme(item.rawValue)))
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("总步数")
                        .font(.system(size: 24, weight: .semibold))
                    Spacer()
                    Text("点选立即重开")
                        .font(.system(size: 20))
                        .foregroundStyle(Color(red: 0.15, green: 0.35, blue: 0.60).opacity(0.75))
                }
                HStack(spacing: 8) {
                    ForEach(Self.stepOptions, id: \.self) { option in
                        Text(option == 0 ? "无限" : "\(option)步")
                            .font(.system(size: 22, weight: stepsChoice == option ? .bold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity)
                            .modifier(SidebarButtonStyle(selected: stepsChoice == option,
                                                         focused: cursor == .steps(option),
                                                         horizontalPadding: 4))
                    }
                }
            }
            HStack(spacing: 16) {
                Text(isMuted ? "🔇 音效关" : "🔊 音效开")
                .modifier(SidebarButtonStyle(selected: !isMuted, focused: cursor == .sound))
                Text(isMusicOn ? "🎵 音乐开" : "🎵 音乐关")
                .modifier(SidebarButtonStyle(selected: isMusicOn, focused: cursor == .music))
            }
            .font(.system(size: 27))
            HStack(spacing: 8) {
                Text("划动灵敏度")
                    .font(.system(size: 24, weight: .semibold))
                ForEach(1...5, id: \.self) { level in
                    Text("\(level)")
                        .font(.system(size: 22, weight: sensitivity == level ? .bold : .regular))
                        .frame(maxWidth: .infinity)
                        .modifier(SidebarButtonStyle(selected: sensitivity == level,
                                                     focused: cursor == .sensitivity(level),
                                                     horizontalPadding: 4))
                }
            }

            Text("方向键/手柄移动，Select/A 选中交换")
                .font(.system(size: 23))
                .foregroundStyle(Color(red: 0.15, green: 0.35, blue: 0.60).opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(32)
        .frame(width: 520, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 36, style: .continuous)
                .fill(.white.opacity(0.88))
                .shadow(color: .black.opacity(0.20), radius: 20, y: 10)
        )
    }

    // MARK: - 焦点导航（手动，方向键不走焦点引擎猜测）

    /// 方向键唯一入口。手柄一次方向可能双路到达（系统 onMoveCommand +
    /// GameController 回调），跨来源同方向 180ms 内只处理一次；手柄活动后
    /// 800ms 内忽略系统路的重复/连发，遥控器单独使用时不受影响。
    private func move(_ direction: MoveCommandDirection, fromGamepad: Bool) {
        let now = Date()
        if !fromGamepad, now < panSuppressUntil { return }
        if fromGamepad {
            if !lastMoveWasGamepad,
               lastMoveDirection == direction,
               now.timeIntervalSince(lastMoveAt) < 0.18 {
                lastGamepadMoveAt = now
                return
            }
            lastGamepadMoveAt = now
        } else if now.timeIntervalSince(lastGamepadMoveAt) < 0.8 {
            return
        }
        lastMoveAt = now
        lastMoveDirection = direction
        lastMoveWasGamepad = fromGamepad
        switch cursor {
        case .board(let position): boardMove(from: position, direction: direction)
        default: sidebarMove(from: cursor, direction: direction)
        }
    }

    /// Select 唯一入口，按光标位置分发。
    /// 300ms 防抖：手柄 A 键同时触发全屏 Button 动作与手柄 pressedChangedHandler，
    /// 不防抖会选中后立即被第二次触发取消；遥控器 Select 连按间隔远大于 300ms 不受影响。
    private func activate() {
        let now = Date()
        guard now.timeIntervalSince(lastActivate) >= 0.3 else { return }
        lastActivate = now
        switch cursor {
        case .board(let position):
            game.select(at: position)
        case .restart:
            game.restart(totalMoves: stepsChoice)
            cursor = .board(Position(row: 3, col: 3))
        case .hint:
            // 高亮一组可交换棋子，光标落到第一颗可直接选中交换。
            if let position = game.showHint() {
                cursor = .board(position)
            }
        case .theme(let raw):
            themeRaw = raw
        case .steps(let option):
            stepsChoice = option
            if game.applySteps(option) {
                cursor = .board(Position(row: 3, col: 3))
            }
        case .sound:
            isMuted.toggle()
            SoundEngine.shared.isMuted = isMuted
        case .music:
            isMusicOn.toggle()
            MusicEngine.shared.isEnabled = isMusicOn
        case .sensitivity(let level):
            sensitivity = level
        }
    }

    /// 棋盘内方向键移动；最右列再按右键进入侧栏「重新开始/再来一局」。
    private func boardMove(from position: Position, direction: MoveCommandDirection,
                           steps: Int = 1) {
        let size = GameViewModel.size
        switch direction {
        case .left:
            let col = max(0, position.col - steps)
            if col != position.col {
                cursor = .board(Position(row: position.row, col: col))
            }
        case .right:
            if position.col < size - 1 {
                cursor = .board(Position(row: position.row,
                                         col: min(size - 1, position.col + steps)))
            } else if steps == 1 {
                cursor = .restart
            }
        case .up:
            let row = max(0, position.row - steps)
            if row != position.row {
                cursor = .board(Position(row: row, col: position.col))
            }
        case .down:
            let row = min(size - 1, position.row + steps)
            if row != position.row {
                cursor = .board(Position(row: row, col: position.col))
            }
        @unknown default:
            break
        }
    }

    /// 一次划动加速：单次 pan 的位移（行程）按瞬时速度增益累计，
    /// 满一格所需行程由灵敏度档位决定（1档640pt…5档160pt）；慢划增益约 1，快划增益封顶 1.5。
    /// 棋盘与右侧工具栏都生效（工具栏阈值减半，2026-12-23 用户回报工具栏划动困难）；pan 没移动光标时不抑制方向键。
    private func handlePan(state: UIGestureRecognizer.State,
                           translation: CGSize, velocity: CGSize) {
        switch state {
        case .began:
            panAccum = .zero
            panMoved = false
            panLastTranslation = translation
            panOnBoard = true
        case .changed:
            guard panOnBoard else { return }
            if case .board = cursor {} else {
                // 工具栏：阈值减半，主导轴逐项移动。
                let delta = CGSize(width: translation.width - panLastTranslation.width,
                                   height: translation.height - panLastTranslation.height)
                panLastTranslation = translation
                panAccum.width += delta.width
                panAccum.height += delta.height
                let threshold = Self.sensitivityCells[min(max(sensitivity, 1), 5) - 1] / 2
                while abs(panAccum.width) >= threshold || abs(panAccum.height) >= threshold {
                    if abs(panAccum.width) >= abs(panAccum.height) {
                        sidebarMove(from: cursor, direction: panAccum.width > 0 ? .right : .left)
                        panAccum.width -= threshold * (panAccum.width > 0 ? 1 : -1)
                    } else {
                        sidebarMove(from: cursor, direction: panAccum.height > 0 ? .down : .up)
                        panAccum.height -= threshold * (panAccum.height > 0 ? 1 : -1)
                    }
                    panMoved = true
                    if case .board = cursor { break }
                }
                return
            }
            guard case .board(let position) = cursor else { return }
            let delta = CGSize(width: translation.width - panLastTranslation.width,
                               height: translation.height - panLastTranslation.height)
            panLastTranslation = translation
            let speed = hypot(velocity.width, velocity.height)
            let gain = 1 + min(speed / 2400, 0.5)
            panAccum.width += delta.width * gain
            panAccum.height += delta.height * gain
            let cell = Self.sensitivityCells[min(max(sensitivity, 1), 5) - 1]
            var pos = position
            if abs(panAccum.width) >= cell {
                let steps = Int(abs(panAccum.width) / cell)
                let direction: MoveCommandDirection = panAccum.width > 0 ? .right : .left
                panAccum.width -= CGFloat(steps) * cell * (panAccum.width > 0 ? 1 : -1)
                boardMove(from: pos, direction: direction, steps: steps)
                panMoved = true
                if case .board(let newPos) = cursor { pos = newPos }
            }
            if abs(panAccum.height) >= cell {
                let steps = Int(abs(panAccum.height) / cell)
                let direction: MoveCommandDirection = panAccum.height > 0 ? .down : .up
                panAccum.height -= CGFloat(steps) * cell * (panAccum.height > 0 ? 1 : -1)
                boardMove(from: pos, direction: direction, steps: steps)
                panMoved = true
            }
        case .ended, .cancelled, .failed:
            if panOnBoard, panMoved {
                panSuppressUntil = Date().addingTimeInterval(0.35)
            }
            panOnBoard = false
            panAccum = .zero
        default:
            break
        }
    }

    /// 侧栏内方向键移动：三行（重开 / 主题 / 音效+音乐）上下切换，
    /// 行内左右切换；每行最左再按左键回到棋盘最后停留的格子。
    private func sidebarMove(from target: FocusTarget, direction: MoveCommandDirection) {
        let themes = TileTheme.allCases
        switch target {
        case .restart:
            switch direction {
            case .left: cursor = .board(lastBoardPosition)
            case .right: cursor = .hint
            case .down: cursor = .theme(themeRaw)
            default: break
            }
        case .hint:
            switch direction {
            case .left: cursor = .restart
            case .down: cursor = .theme(themeRaw)
            default: break
            }
        case .theme(let raw):
            // 主题 2x2 网格：0,1 上行 2,3 下行。
            let index = themes.firstIndex { $0.rawValue == raw } ?? 0
            switch direction {
            case .left:
                cursor = index % 2 == 1 ? .theme(themes[index - 1].rawValue)
                                       : .board(lastBoardPosition)
            case .right:
                if index % 2 == 0, index + 1 < themes.count {
                    cursor = .theme(themes[index + 1].rawValue)
                }
            case .up:
                cursor = index >= 2 ? .theme(themes[index - 2].rawValue) : .restart
            case .down:
                if index < 2, index + 2 < themes.count {
                    cursor = .theme(themes[index + 2].rawValue)
                } else {
                    cursor = .steps(stepsChoice)
                }
            @unknown default: break
            }
        case .sound:
            switch direction {
            case .left: cursor = .board(lastBoardPosition)
            case .right: cursor = .music
            case .up: cursor = .steps(stepsChoice)
            case .down: cursor = .sensitivity(sensitivity)
            default: break
            }
        case .music:
            switch direction {
            case .left: cursor = .sound
            case .up: cursor = .steps(stepsChoice)
            case .down: cursor = .sensitivity(sensitivity)
            default: break
            }
        case .sensitivity(let level):
            switch direction {
            case .left:
                cursor = level > 1 ? .sensitivity(level - 1) : .board(lastBoardPosition)
            case .right:
                if level < 5 { cursor = .sensitivity(level + 1) }
            case .up: cursor = .sound
            default: break
            }
        case .steps(let option):
            let index = Self.stepOptions.firstIndex(of: option) ?? 1
            switch direction {
            case .left:
                cursor = index > 0 ? .steps(Self.stepOptions[index - 1]) : .board(lastBoardPosition)
            case .right:
                if index + 1 < Self.stepOptions.count { cursor = .steps(Self.stepOptions[index + 1]) }
            case .up: cursor = .theme(themeRaw)
            case .down: cursor = .sound
            @unknown default: break
            }
        case .board:
            break
        }
    }

    /// 得分卡两行：得分一行、最高一行，大分数也不截断。
    private var scoreCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(game.isNewRecord ? "得分 🎉" : "得分")
                    .lineLimit(1)
                    .foregroundStyle(Color(red: 0.20, green: 0.40, blue: 0.65))
                Spacer()
                Text("\(game.score)")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.05, green: 0.25, blue: 0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.25), value: game.score)
            }
            HStack {
                Text("最高")
                    .lineLimit(1)
                    .foregroundStyle(Color(red: 0.20, green: 0.40, blue: 0.65))
                Spacer()
                Text("\(game.bestScore)")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.05, green: 0.25, blue: 0.55).opacity(0.75))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .font(.system(size: 32, weight: .semibold))
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(Color(red: 0.85, green: 0.94, blue: 1.00),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func statCard(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(Color(red: 0.20, green: 0.40, blue: 0.65))
            Spacer()
            Text(value)
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundStyle(Color(red: 0.05, green: 0.25, blue: 0.55))
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.25), value: value)
        }
        .font(.system(size: 32, weight: .semibold))
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(Color(red: 0.85, green: 0.94, blue: 1.00),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// 把 pan 识别器挂到窗口上捕获触控板划动，不做覆盖层、不拦截焦点与 Select。
struct TouchPanAttach: UIViewRepresentable {
    var onPan: (UIGestureRecognizer.State, CGSize, CGSize) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPan: onPan) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            let pan = UIPanGestureRecognizer(
                target: context.coordinator,
                action: #selector(Coordinator.handle(_:)))
            pan.cancelsTouchesInView = false
            window.addGestureRecognizer(pan)
            context.coordinator.recognizer = pan
            context.coordinator.window = window
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onPan = onPan
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        if let pan = coordinator.recognizer {
            coordinator.window?.removeGestureRecognizer(pan)
        }
    }

    final class Coordinator: NSObject {
        var onPan: (UIGestureRecognizer.State, CGSize, CGSize) -> Void
        var recognizer: UIPanGestureRecognizer?
        weak var window: UIWindow?
        init(onPan: @escaping (UIGestureRecognizer.State, CGSize, CGSize) -> Void) {
            self.onPan = onPan
        }
        @objc func handle(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let t = recognizer.translation(in: view)
            let v = recognizer.velocity(in: view)
            onPan(recognizer.state,
                  CGSize(width: t.x, height: t.y),
                  CGSize(width: v.x, height: v.y))
        }
    }
}

/// 全屏容器按钮样式：无按压缩放/高亮动画，点击选中画面不抖。
struct NoPressEffectButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

/// 侧栏按钮样式：深蓝底白字（默认 tvOS 样式在白色卡片上白字白底看不清）；
/// 焦点时橙黄描边+放大+投影。selected 表示当前生效项（主题/开关开），底色更深。
struct SidebarButtonStyle: ViewModifier {
    var selected: Bool = true
    var focused: Bool = false
    var horizontalPadding: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(selected
                          ? Color(red: 0.04, green: 0.22, blue: 0.55)
                          : Color(red: 0.35, green: 0.55, blue: 0.80))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color(red: 1.00, green: 0.70, blue: 0.10),
                                  lineWidth: focused ? 5 : 0)
            )
            .scaleEffect(focused ? 1.10 : 1.0)
            .shadow(color: .black.opacity(focused ? 0.35 : 0.12),
                    radius: focused ? 14 : 4, y: 4)
            .animation(.easeOut(duration: 0.08), value: focused)
    }
}

#Preview {
    ContentView()
}
