// 改动记录：2026-12-18 新增游戏手柄支持（十字键+左摇杆移动光标、A 键确认；
//   单一焦点容器后手柄事件不走 onMoveCommand，须单独监听 GameController）
//   摇杆阈值 0.55 取主导轴；按住连发：首次立即、停顿 0.35s 后每 0.13s 一格。
import Foundation
import GameController
import SwiftUI

/// 蓝牙手柄监听：把十字键/左摇杆映射成 MoveCommandDirection、
/// A 键映射成确认，与遥控器共用 ContentView 的 move/activate 入口。
/// Siri 遥控器是 microGamepad（无 extendedGamepad），不在这里处理，
/// 继续走 onMoveCommand，避免双重移动。
final class GamepadController: ObservableObject {
    var onMove: ((MoveCommandDirection) -> Void)?
    var onActivate: (() -> Void)?

    private var observers: [NSObjectProtocol] = []
    private var started = false

    /// 当前按住的方向与连发状态。
    private var heldDirection: MoveCommandDirection?
    private var repeatTimer: Timer?
    private var lastFire = Date.distantPast
    private var fireCount = 0

    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .GCControllerDidConnect, object: nil, queue: .main
        ) { [weak self] note in
            if let controller = note.object as? GCController {
                self?.configure(controller)
            }
        })
        observers.append(center.addObserver(
            forName: .GCControllerDidDisconnect, object: nil, queue: .main
        ) { [weak self] _ in
            self?.stopHold()
        })
        GCController.controllers().forEach(configure)
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        repeatTimer?.invalidate()
    }

    private func configure(_ controller: GCController) {
        guard let pad = controller.extendedGamepad else { return }
        // 任一元素变化都重算当前方向，十字键与摇杆共用一套按住/连发逻辑。
        pad.valueChangedHandler = { [weak self] pad, _ in
            self?.updateHold(from: pad)
        }
        pad.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { self?.onActivate?() }
        }
    }

    /// 由十字键（优先）或左摇杆（阈值+主导轴）算出当前想走的方向。
    private func desiredDirection(from pad: GCExtendedGamepad) -> MoveCommandDirection? {
        let dpad = pad.dpad
        if dpad.left.isPressed { return .left }
        if dpad.right.isPressed { return .right }
        if dpad.up.isPressed { return .up }
        if dpad.down.isPressed { return .down }

        let stick = pad.leftThumbstick
        let x = stick.xAxis.value
        let y = stick.yAxis.value
        let threshold: Float = 0.55
        guard max(abs(x), abs(y)) >= threshold else { return nil }
        if abs(x) >= abs(y) {
            return x > 0 ? .right : .left
        }
        // 摇杆 y 轴向上为正。
        return y > 0 ? .up : .down
    }

    private func updateHold(from pad: GCExtendedGamepad) {
        let direction = desiredDirection(from: pad)
        guard direction != heldDirection else { return }
        stopHold()
        guard let direction else { return }
        heldDirection = direction
        fire(direction)
        // 连发：按住停顿 0.35s 后开始，每 0.13s 一格（防抖+可控）。
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self, let held = self.heldDirection else { return }
            let interval: TimeInterval = self.fireCount <= 1 ? 0.35 : 0.13
            if Date().timeIntervalSince(self.lastFire) >= interval {
                self.fire(held)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
    }

    private func fire(_ direction: MoveCommandDirection) {
        lastFire = Date()
        fireCount += 1
        onMove?(direction)
    }

    private func stopHold() {
        heldDirection = nil
        fireCount = 0
        repeatTimer?.invalidate()
        repeatTimer = nil
    }
}
