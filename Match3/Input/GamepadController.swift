// 改动记录：2026-12-18 新增游戏手柄支持（十字键+左摇杆移动光标、A 键确认；
//   单一焦点容器后手柄事件不走 onMoveCommand，须单独监听 GameController）
//   摇杆阈值 0.55 取主导轴；按住连发：首次立即、停顿 0.35s 后每 0.13s 一格。
// 改动记录：2026-12-19 10:40 修手柄方向乱走：十字键斜按不乱选、摇杆死区 0.72+
//   主导轴比例+回中迟滞、方向切换 70ms 稳定确认、连发放慢至 0.45s 后每 0.18s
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
    private var pendingDirection: MoveCommandDirection?
    private var pendingTimer: Timer?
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

    /// 由十字键（优先）或左摇杆算出当前想走的方向。
    /// 十字键斜按（两轴等值）时保持原方向、无原方向则不走，避免按优先级乱选；
    /// 摇杆死区加大并要求主导轴明显占优，斜推中间区保持原方向防来回翻。
    private func desiredDirection(from pad: GCExtendedGamepad) -> MoveCommandDirection? {
        let dpad = pad.dpad
        let dx = dpad.xAxis.value
        let dy = dpad.yAxis.value
        if max(abs(dx), abs(dy)) >= 0.5 {
            if abs(dx) > abs(dy) { return dx > 0 ? .right : .left }
            if abs(dy) > abs(dx) { return dy > 0 ? .up : .down }
            // 斜按两轴等值：原方向仍是其中一个分量就保持，否则不移动。
            switch heldDirection {
            case .left where dx < 0, .right where dx > 0,
                 .up where dy > 0, .down where dy < 0:
                return heldDirection
            default:
                return nil
            }
        }

        let stick = pad.leftThumbstick
        let x = stick.xAxis.value
        let y = stick.yAxis.value
        // 起推阈值 0.72 防漂移；已在走时 0.48 回中迟滞，避免临界抖动反复启停。
        let threshold: Float = heldDirection == nil ? 0.72 : 0.48
        guard max(abs(x), abs(y)) >= threshold else { return nil }
        if abs(x) >= abs(y) * 1.35 {
            return x > 0 ? .right : .left
        }
        if abs(y) >= abs(x) * 1.35 {
            // 摇杆 y 轴向上为正。
            return y > 0 ? .up : .down
        }
        // 斜推中间区：保持原方向（分量相符时），不来回翻。
        switch heldDirection {
        case .left where x < 0, .right where x > 0,
             .up where y > 0, .down where y < 0:
            return heldDirection
        default:
            return nil
        }
    }

    private func updateHold(from pad: GCExtendedGamepad) {
        let direction = desiredDirection(from: pad)
        if direction == heldDirection {
            cancelPending()
            return
        }
        guard let direction else {
            stopHold()
            return
        }
        guard heldDirection != nil else {
            startHold(direction)
            return
        }
        // 已按住一个方向时切换到新方向须稳定 70ms，滤掉斜按/摇杆扫过的瞬时方向。
        guard pendingDirection != direction else { return }
        cancelPending()
        pendingDirection = direction
        let timer = Timer(timeInterval: 0.07, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.pendingTimer = nil
            let pending = self.pendingDirection
            self.pendingDirection = nil
            if pending == direction, self.desiredDirection(from: pad) == direction {
                self.startHold(direction)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pendingTimer = timer
    }

    private func startHold(_ direction: MoveCommandDirection) {
        stopHold()
        heldDirection = direction
        fire(direction)
        // 连发：按住停顿 0.45s 后开始，每 0.18s 一格（防抖+可控）。
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self, let held = self.heldDirection else { return }
            let interval: TimeInterval = self.fireCount <= 1 ? 0.45 : 0.18
            if Date().timeIntervalSince(self.lastFire) >= interval {
                self.fire(held)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
    }

    private func cancelPending() {
        pendingDirection = nil
        pendingTimer?.invalidate()
        pendingTimer = nil
    }

    private func fire(_ direction: MoveCommandDirection) {
        lastFire = Date()
        fireCount += 1
        onMove?(direction)
    }

    private func stopHold() {
        cancelPending()
        heldDirection = nil
        fireCount = 0
        repeatTimer?.invalidate()
        repeatTimer = nil
    }
}
