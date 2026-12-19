// 改动记录：2026-12-19 11:45 修提示抖动不停（repeatForever 改有限 repeatCount 约3.4秒自停，熄灭时动画归零）
// 改动记录：2026-12-19 11:28 提示高亮（青绿发光描边+抖动呼吸）
// 改动记录：2026-12-18 修选中抖动（描边定宽只变色、去选中动画，尺寸/布局不变）
// 改动记录：2026-12-18 光标跟手优化（动画 0.22s 弹簧→0.08s、非光标格去阴影、Equatable 跳过无关格重绘，连续按方向不拖）
// 改动记录：2026-12-18 光标改手动状态传入（弃系统焦点引擎，防双重移动乱跳）
// 改动记录：2026-12-18 新建棋子视图（焦点放大/选中描边/消除过渡）
// 改动记录：2026-12-18 卡通动物风：动物 emoji + 径向高光圆润底、顶部反光、选中黄框
// 改动记录：2026-12-18 棋子 emoji 随主题切换
// 改动记录：2026-12-18 消除动画（放大+淡出+星星粒子迸溅，连锁更夸张）；
//             matchedGeometry 跨格滑动（交换/下落），新棋子从上方滑入
import SwiftUI

/// 单颗棋子的外观。焦点状态由 tvOS 焦点引擎驱动（遥控器方向键移动）。
struct TileView: View, Equatable {
    /// 光标移动时只有新旧两格变化，其余 62 格跳过重绘，连续按键跟手。
    static func == (lhs: TileView, rhs: TileView) -> Bool {
        lhs.tile == rhs.tile
            && lhs.isSelected == rhs.isSelected
            && lhs.theme == rhs.theme
            && lhs.isClearing == rhs.isClearing
            && lhs.clearingCombo == rhs.clearingCombo
            && lhs.isSwapping == rhs.isSwapping
            && lhs.isCursor == rhs.isCursor
            && lhs.isHinted == rhs.isHinted
    }
    let tile: Tile?
    let isSelected: Bool
    var theme: TileTheme = .animals
    /// 消除动画阶段：放大、淡出、粒子迸溅。
    var isClearing = false
    /// 连锁层数，越高放大倍数与粒子数越大。
    var clearingCombo = 1
    /// 交换中：轻微放大配合滑动。
    var isSwapping = false
    /// matchedGeometry 命名空间，让同一颗棋子跨格平滑移动。
    var namespace: Namespace.ID?

    var isCursor = false
    /// 提示高亮：青绿发光描边 + 抖动，几秒后由 ViewModel 熄灭。
    var isHinted = false
    @State private var hintPulse = false

    var body: some View {
        ZStack {
            // 空格底（棋子消除/下落期间露出的深蓝格）。
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(emptyFill)
                .frame(width: 92, height: 92)
            if let tile {
                tileFace(tile)
            }
            if isClearing, let tile {
                BurstView(color: tile.kind.lightColor, combo: clearingCombo)
            }
        }
        .frame(width: 92, height: 92)
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(borderColor, lineWidth: borderWidth)
        }
        .overlay {
            if isHinted {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color(red: 0.10, green: 1.00, blue: 0.75),
                                  lineWidth: 7)
                    .shadow(color: Color(red: 0.10, green: 1.00, blue: 0.75).opacity(0.9),
                            radius: hintPulse ? 18 : 6)
            }
        }
        .scaleEffect(isClearing ? 1.0 : (isHinted ? (hintPulse ? 1.13 : 1.05)
                                         : (isCursor ? 1.09 : 1.0)))
        .rotationEffect(.degrees(isHinted ? (hintPulse ? 4 : -4) : 0))
        .offset(x: isHinted ? (hintPulse ? 3 : -3) : 0)
        .shadow(color: .black.opacity(isCursor ? 0.5 : 0),
                radius: isCursor ? 10 : 0, y: 4)
        .animation(.easeOut(duration: 0.08), value: isCursor)
        // 提示熄灭时缩放/旋转/偏移以普通动画归零，覆盖抖动动画防残留。
        .animation(.easeOut(duration: 0.15), value: isHinted)
        .onChange(of: isHinted) { _, hinted in
            if hinted {
                // 有限次抖动：0.28s x2 x6 约 3.4 秒自停，不用 repeatForever
                // （无限动画在状态清除后可能残留，导致棋子一直摇）。
                hintPulse = false
                withAnimation(.easeInOut(duration: 0.28).repeatCount(6, autoreverses: true)) {
                    hintPulse = true
                }
            } else {
                withAnimation(.easeOut(duration: 0.15)) {
                    hintPulse = false
                }
            }
        }
        .zIndex(isClearing || isSwapping || isHinted ? 2 : 1)
    }

    /// 棋子本体：高光底 + emoji。消除时放大淡出，交换时微放大。
    private func tileFace(_ tile: Tile) -> some View {
        let clearScale = 1.30 + CGFloat(min(clearingCombo - 1, 3)) * 0.16
        let tilt = (tile.kind.rawValue % 2 == 0 ? 1.0 : -1.0)
            * Double(min(clearingCombo, 3)) * 7.0
        return ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(RadialGradient(
                    colors: [tile.kind.lightColor, tile.kind.color],
                    center: UnitPoint(x: 0.35, y: 0.30),
                    startRadius: 6,
                    endRadius: 78
                ))
            // 顶部反光，营造参考图那种圆润高光感。
            Ellipse()
                .fill(.white.opacity(0.35))
                .frame(width: 56, height: 26)
                .offset(y: -28)
                .blur(radius: 3)
            Text(theme.face(for: tile.kind).emoji)
                .font(.system(size: 54))
                .shadow(color: .black.opacity(0.30), radius: 2, y: 2)
        }
        .frame(width: 92, height: 92)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .matchedTile(id: tile.id, in: namespace)
        .scaleEffect(isClearing ? clearScale : (isSwapping ? 1.08 : 1.0))
        .rotationEffect(.degrees(isClearing ? tilt : 0))
        .opacity(isClearing ? 0 : 1)
        .animation(.easeOut(duration: 0.28 + Double(min(clearingCombo - 1, 2)) * 0.05),
                   value: isClearing)
        .animation(.spring(response: 0.30, dampingFraction: 0.82), value: isSwapping)
        .transition(.asymmetric(
            insertion: .offset(y: -160).combined(with: .opacity),
            removal: .scale(scale: 1.35).combined(with: .opacity)
        ))
    }

    private var emptyFill: RadialGradient {
        RadialGradient(
            colors: [Color(red: 0.10, green: 0.18, blue: 0.38),
                     Color(red: 0.05, green: 0.10, blue: 0.26)],
            center: .center,
            startRadius: 6,
            endRadius: 78
        )
    }

    private var borderColor: Color {
        if isSelected { return Color(red: 1.0, green: 0.84, blue: 0.10) }
        if isCursor { return .white }
        return .white.opacity(0.18)
    }

    /// 描边定宽只变色：选中/光标切换不改变尺寸，避免画面抖动。
    private var borderWidth: CGFloat { 4 }
}

/// 消除粒子迸溅：星星/圆点向四周飞散 + 一圈扩散光环。
/// 连锁越高粒子越多、飞得越远。出现即播放一次（约 0.3s）。
private struct BurstView: View {
    let color: Color
    let combo: Int

    @State private var progress: CGFloat = 0

    private var count: Int { min(8 + combo * 4, 20) }

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.85), lineWidth: 4)
                .frame(width: 36 + progress * (90 + CGFloat(combo) * 22),
                       height: 36 + progress * (90 + CGFloat(combo) * 22))
                .opacity(Double(1 - progress))
            ForEach(0..<count, id: \.self) { index in
                particle(index)
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeOut(duration: 0.30 + Double(min(combo - 1, 2)) * 0.05)) {
                progress = 1
            }
        }
    }

    private func particle(_ index: Int) -> some View {
        let angle = Double(index) / Double(count) * 2 * Double.pi
            + (index % 2 == 0 ? 0.0 : 0.18)
        let reach = (54.0 + Double(combo) * 11.0)
            * (index % 3 == 0 ? 1.28 : (index % 3 == 1 ? 0.85 : 1.05))
        let isStar = index % 3 == 0
        return Text(isStar ? "✦" : "●")
            .font(.system(size: isStar ? 20 + CGFloat(combo) * 3 : 9 + CGFloat(combo) * 2))
            .foregroundStyle(index % 2 == 0 ? color : .white)
            .shadow(color: color.opacity(0.8), radius: 4)
            .scaleEffect(0.5 + progress * 0.9)
            .rotationEffect(.degrees(Double(progress) * (index % 2 == 0 ? 120 : -120)))
            .offset(x: CGFloat(cos(angle) * reach) * progress,
                    y: CGFloat(sin(angle) * reach) * progress)
            .opacity(Double(1 - progress))
    }
}

private extension View {
    /// 有命名空间时启用 matchedGeometry（跨格滑动），否则原样返回。
    @ViewBuilder
    func matchedTile(id: UUID, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            matchedGeometryEffect(id: id, in: namespace)
        } else {
            self
        }
    }
}
