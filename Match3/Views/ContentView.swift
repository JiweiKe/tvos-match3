// 改动记录：2026-12-18 新建主界面（8x8 棋盘焦点引擎 + 计分/步数侧栏）
// 改动记录：2026-12-18 卡通动物风：蓝天渐变+云朵背景、深蓝棋盘底、侧栏白色圆角卡片
// 改动记录：2026-12-18 主题切换+静音开关；云朵裁剪防白色椭圆溢出到侧栏右侧
// 改动记录：2026-12-18 消除/交换/下落动画接线（matchedGeometry+连锁横幅）；焦点移动木琴声
// 改动记录：2026-12-18 背景音乐开关（与音效分开）；进游戏自动播、退后台暂停
// 改动记录：2026-12-18 焦点修复：统一 FocusTarget+onMoveCommand 手动导航（最右列右键进侧栏、侧栏左键回棋盘）；侧栏按钮深蓝底白字+焦点描边放大；游戏结束自动落焦再来一局
import SwiftUI

/// 全屏统一焦点目标：棋盘格子与侧栏按钮共用一个 FocusState，
/// 方向键导航全部手动处理，避免焦点引擎把光标困在棋盘里出不去。
enum FocusTarget: Hashable {
    case board(Position)
    case restart
    case theme(String)   // TileTheme.rawValue
    case sound
    case music
}

struct ContentView: View {
    @StateObject private var game = GameViewModel()
    @FocusState private var focus: FocusTarget?
    /// 离开棋盘前最后停留的格子，从侧栏按左键回到这里。
    @State private var lastBoardPosition = Position(row: 3, col: 3)
    @AppStorage("match3Theme") private var themeRaw = TileTheme.animals.rawValue
    @State private var isMuted = SoundEngine.shared.isMuted
    @State private var isMusicOn = MusicEngine.shared.isEnabled
    @Environment(\.scenePhase) private var scenePhase
    /// 棋子跨格滑动（交换/下落）的 matchedGeometry 命名空间。
    @Namespace private var tileNamespace
    /// 开局自动落焦不发声，落焦稳定后再启用焦点声。
    @State private var focusSoundReady = false

    private var theme: TileTheme { TileTheme(rawValue: themeRaw) ?? .animals }

    var body: some View {
        ZStack {
            skyBackground
            HStack(alignment: .center, spacing: 64) {
                boardView
                sidePanel
            }
            .padding(56)
        }
        .onAppear {
            // 初始焦点落在棋盘中心附近，遥控器方向键即可移动光标。
            focus = .board(Position(row: 3, col: 3))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                focusSoundReady = true
            }
            MusicEngine.shared.start()
        }
        .onChange(of: scenePhase) { _, phase in
            // 退到后台暂停音乐，回前台续播。
            if phase == .active {
                MusicEngine.shared.start()
            } else {
                MusicEngine.shared.pause()
            }
        }
        .onChange(of: focus) { _, newValue in
            guard case .board(let position) = newValue else { return }
            lastBoardPosition = position
            // 焦点在棋盘上移动时轻响一声木琴音（音高随位置走五声音阶）。
            guard focusSoundReady, !game.isResolving else { return }
            SoundEngine.shared.focusMove(row: position.row, col: position.col)
        }
        .onChange(of: game.isGameOver) { _, over in
            // 步数用完（消除动画结束）后焦点自动落到「再来一局」。
            if over { focus = .restart }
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
        return Button {
            game.select(at: position)
        } label: {
            TileView(tile: tile,
                     isSelected: game.selected == position,
                     theme: theme,
                     isClearing: game.clearing.contains(position),
                     clearingCombo: game.clearingCombo,
                     isSwapping: game.swapping.contains(position),
                     namespace: tileNamespace)
        }
        .buttonStyle(.plain)
        .focused($focus, equals: .board(position))
        .onMoveCommand { direction in
            boardMove(from: position, direction: direction)
        }
        .accessibilityLabel(tile.map { "\(theme.face(for: $0.kind).name)，第\(row + 1)行第\(col + 1)列" }
                            ?? "空格")
    }

    // MARK: - 侧栏（白色圆角卡片）

    private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("🐾 消消乐")
                .font(.system(size: 64, weight: .heavy, design: .rounded))
                .foregroundStyle(Color(red: 0.05, green: 0.25, blue: 0.55))

            statCard(title: "得分", value: "\(game.score)")
            statCard(title: "剩余步数", value: "\(game.movesLeft) / \(GameViewModel.maxMoves)")

            Text(game.message)
                .font(.title3.weight(.medium))
                .foregroundStyle(Color(red: 0.10, green: 0.30, blue: 0.55))
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 96, alignment: .topLeading)

            Button {
                game.restart()
                focus = .board(Position(row: 3, col: 3))
            } label: {
                Text(game.isGameOver ? "再来一局" : "重新开始")
                    .font(.title2.weight(.bold))
                    .padding(.horizontal, 36)
                    .padding(.vertical, 16)
            }
            .disabled(game.isResolving)

            HStack(spacing: 16) {
                ForEach(TileTheme.allCases) { item in
                    Button(item.title) { themeRaw = item.rawValue }
                        .font(.callout.weight(theme == item ? .bold : .regular))
                        .buttonStyle(SidebarButtonStyle(selected: theme == item))
                        .focused($focus, equals: .theme(item.rawValue))
                        .onMoveCommand { direction in
                            sidebarMove(from: .theme(item.rawValue), direction: direction)
                        }
                }
            }
            HStack(spacing: 16) {
                Button(isMuted ? "🔇 音效关" : "🔊 音效开") {
                    isMuted.toggle()
                    SoundEngine.shared.isMuted = isMuted
                }
                .buttonStyle(SidebarButtonStyle(selected: !isMuted))
                .focused($focus, equals: .sound)
                .onMoveCommand { direction in
                    sidebarMove(from: .sound, direction: direction)
                }
                Button(isMusicOn ? "🎵 音乐开" : "🎵 音乐关") {
                    isMusicOn.toggle()
                    MusicEngine.shared.isEnabled = isMusicOn
                }
                .buttonStyle(SidebarButtonStyle(selected: isMusicOn))
                .focused($focus, equals: .music)
                .onMoveCommand { direction in
                    sidebarMove(from: .music, direction: direction)
                }
            }
            .font(.callout)

            Text("遥控器：方向键移动光标，Select 选中/交换。\n三只以上同种棋子相连消除，连锁有倍率加分。")
                .font(.callout)
                .foregroundStyle(Color(red: 0.15, green: 0.35, blue: 0.60).opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(36)
        .frame(width: 500, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 36, style: .continuous)
                .fill(.white.opacity(0.88))
                .shadow(color: .black.opacity(0.20), radius: 20, y: 10)
        )
    }

    // MARK: - 焦点导航（手动，方向键不走焦点引擎猜测）

    /// 棋盘内方向键移动；最右列再按右键进入侧栏「重新开始/再来一局」。
    private func boardMove(from position: Position, direction: MoveCommandDirection) {
        let size = GameViewModel.size
        switch direction {
        case .left:
            if position.col > 0 {
                focus = .board(Position(row: position.row, col: position.col - 1))
            }
        case .right:
            if position.col < size - 1 {
                focus = .board(Position(row: position.row, col: position.col + 1))
            } else {
                focus = .restart
            }
        case .up:
            if position.row > 0 {
                focus = .board(Position(row: position.row - 1, col: position.col))
            }
        case .down:
            if position.row < size - 1 {
                focus = .board(Position(row: position.row + 1, col: position.col))
            }
        @unknown default:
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
            case .left: focus = .board(lastBoardPosition)
            case .down: focus = .theme(themeRaw)
            default: break
            }
        case .theme(let raw):
            let index = themes.firstIndex { $0.rawValue == raw } ?? 0
            switch direction {
            case .left:
                focus = index > 0 ? .theme(themes[index - 1].rawValue)
                                  : .board(lastBoardPosition)
            case .right:
                if index < themes.count - 1 { focus = .theme(themes[index + 1].rawValue) }
            case .up: focus = .restart
            case .down: focus = .sound
            @unknown default: break
            }
        case .sound:
            switch direction {
            case .left: focus = .board(lastBoardPosition)
            case .right: focus = .music
            case .up: focus = .theme(themeRaw)
            default: break
            }
        case .music:
            switch direction {
            case .left: focus = .sound
            case .up: focus = .theme(themeRaw)
            default: break
            }
        case .board:
            break
        }
    }

    private func statCard(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(Color(red: 0.20, green: 0.40, blue: 0.65))
            Spacer()
            Text(value)
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .foregroundStyle(Color(red: 0.05, green: 0.25, blue: 0.55))
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.25), value: value)
        }
        .font(.title2.weight(.semibold))
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(Color(red: 0.85, green: 0.94, blue: 1.00),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// 侧栏按钮样式：深蓝底白字（默认 tvOS 样式在白色卡片上白字白底看不清）；
/// 焦点时橙黄描边+放大+投影。selected 表示当前生效项（主题/开关开），底色更深。
struct SidebarButtonStyle: ButtonStyle {
    var selected: Bool = true
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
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
                                  lineWidth: isFocused ? 5 : 0)
            )
            .scaleEffect(isFocused ? 1.10 : 1.0)
            .shadow(color: .black.opacity(isFocused ? 0.35 : 0.12),
                    radius: isFocused ? 14 : 4, y: 4)
            .animation(.spring(response: 0.22, dampingFraction: 0.8), value: isFocused)
    }
}

#Preview {
    ContentView()
}
