// 改动记录：2026-12-18 新建棋子视图（焦点放大/选中描边/消除过渡）
// 改动记录：2026-12-18 卡通动物风：动物 emoji + 径向高光圆润底、顶部反光、选中黄框
// 改动记录：2026-12-18 棋子 emoji 随主题切换
import SwiftUI

/// 单颗棋子的外观。焦点状态由 tvOS 焦点引擎驱动（遥控器方向键移动）。
struct TileView: View {
    let tile: Tile?
    let isSelected: Bool
    var theme: TileTheme = .animals

    @Environment(\.isFocused) private var isFocused

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(baseFill)
            if let tile {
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
        }
        .frame(width: 92, height: 92)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(borderColor, lineWidth: borderWidth)
        }
        .scaleEffect(isFocused ? 1.12 : 1.0)
        .shadow(color: .black.opacity(isFocused ? 0.5 : 0.25),
                radius: isFocused ? 14 : 4, y: 4)
        .animation(.spring(response: 0.22, dampingFraction: 0.8), value: isFocused)
        .animation(.easeInOut(duration: 0.15), value: isSelected)
        .transition(.scale.combined(with: .opacity))
    }

    /// 径向高光底：左上亮、边缘深；空格为深蓝棋盘格底。
    private var baseFill: RadialGradient {
        if let tile {
            return RadialGradient(
                colors: [tile.kind.lightColor, tile.kind.color],
                center: UnitPoint(x: 0.35, y: 0.30),
                startRadius: 6,
                endRadius: 78
            )
        }
        return RadialGradient(
            colors: [Color(red: 0.10, green: 0.18, blue: 0.38),
                     Color(red: 0.05, green: 0.10, blue: 0.26)],
            center: .center,
            startRadius: 6,
            endRadius: 78
        )
    }

    private var borderColor: Color {
        if isSelected { return Color(red: 1.0, green: 0.84, blue: 0.10) }
        if isFocused { return .white }
        return .white.opacity(0.18)
    }

    private var borderWidth: CGFloat {
        if isSelected { return 6 }
        if isFocused { return 4 }
        return 1
    }
}
