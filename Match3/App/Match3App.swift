// 改动记录：2026-12-19 10:32 禁用idle timer防游戏中进屏保，退出恢复
// 改动记录：2026-12-18 新建 tvOS App 入口（SwiftUI 生命周期）
import SwiftUI
import UIKit

@main
struct Match3App: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
                .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        }
    }
}
