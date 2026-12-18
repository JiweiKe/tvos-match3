// 改动记录：2026-12-18 新增消除声效（AVAudioEngine 程序合成，无外部音频文件）
// 改动记录：2026-12-18 焦点移动轻柔木琴/水滴音（五声音阶随位置、音量克制+限频）；
//             选中改清脆铃铛+泡泡音（非谐泛音衰减）
import AVFoundation
import Foundation

/// 合成音效：焦点移动/选中/交换/消除 pop（连锁音高递增）/无效/结束。
final class SoundEngine {
    static let shared = SoundEngine()
    var isMuted = UserDefaults.standard.bool(forKey: "match3Muted") {
        didSet { UserDefaults.standard.set(isMuted, forKey: "match3Muted") }
    }

    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var started = false
    private var lastFocusSound = Date.distantPast

    private init() {
        for _ in 0..<6 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            players.append(player)
        }
    }

    /// 焦点移动：轻柔木琴/水滴短音。音高随格子位置走五声音阶，
    /// 快速连按限频，音量压得很低，不刺耳。
    func focusMove(row: Int, col: Int) {
        let now = Date()
        guard now.timeIntervalSince(lastFocusSound) > 0.045 else { return }
        lastFocusSound = now
        let scale: [Double] = [659.25, 783.99, 880.0, 987.77, 1174.66]
        let freq = scale[abs(row + col) % scale.count]
        render(duration: 0.14, volume: 0.13) { t in
            // 木琴：基频快速衰减 + 高次泛音一闪而过；水滴感来自音高微升。
            let sweep = 1.0 + 0.06 * (1.0 - exp(-t * 60))
            let body = sin(2 * Double.pi * freq * sweep * t) * exp(-t * 34)
            let ping = sin(2 * Double.pi * freq * 4.0 * t) * 0.22 * exp(-t * 95)
            return (body + ping) / 1.22
        }
    }

    /// 点击选中：清脆铃铛（非谐泛音长衰减）叠一个上滑泡泡音。
    func select() {
        render(duration: 0.34, volume: 0.22) { t in
            let freq = 1318.5  // E6
            let bell = sin(2 * Double.pi * freq * t) * exp(-t * 13)
                + sin(2 * Double.pi * freq * 2.74 * t) * 0.34 * exp(-t * 26)
                + sin(2 * Double.pi * freq * 5.43 * t) * 0.12 * exp(-t * 48)
            // 泡泡：频率指数上滑 620→约1400Hz，相位用解析积分。
            let bubblePhase = 2 * Double.pi * 620 * (exp(8 * t) - 1) / 8
            let bubble = sin(bubblePhase) * 0.38 * exp(-t * 30)
            return (bell + bubble) / 1.84
        }
    }
    func swap() { tone(from: 440, to: 660, duration: 0.12, volume: 0.30) }
    func invalid() { tone(from: 220, to: 160, duration: 0.18, volume: 0.30) }

    /// 消除 pop：连锁越高音高越高（五声音阶上行）。
    func pop(combo: Int) {
        let scale: [Double] = [523.25, 587.33, 659.25, 783.99, 880.0, 1046.5, 1174.7, 1318.5]
        let base = scale[min(max(combo - 1, 0), scale.count - 1)]
        tone(from: base, to: base * 1.5, duration: 0.16, volume: 0.45)
    }

    func gameOver() {
        tone(from: 659.25, to: 659.25, duration: 0.18, volume: 0.35)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            self?.tone(from: 523.25, to: 523.25, duration: 0.18, volume: 0.35)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { [weak self] in
            self?.tone(from: 392.0, to: 392.0, duration: 0.35, volume: 0.35)
        }
    }

    /// 通用合成渲染：sample(t) 给出归一化波形，自带 3ms 淡入/5ms 淡出防爆音。
    private func render(duration: Double, volume: Float, sample: (Double) -> Double) {
        guard !isMuted, ensureStarted() else { return }
        let sampleRate = format.sampleRate
        let frames = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let data = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = frames
        for i in 0..<Int(frames) {
            let t = Double(i) / sampleRate
            let attack = min(Double(i) / (sampleRate * 0.003), 1.0)
            let release = min(Double(Int(frames) - i) / (sampleRate * 0.005), 1.0)
            let value = sample(t) * attack * release
            data[i] = Float(max(-1.0, min(1.0, value))) * volume
        }
        play(buffer)
    }

    private func tone(from startFreq: Double, to endFreq: Double,
                      duration: Double, volume: Float) {
        var phase = 0.0
        let sampleRate = format.sampleRate
        render(duration: duration, volume: volume) { t in
            let progress = t / duration
            let freq = startFreq + (endFreq - startFreq) * progress
            phase += 2 * Double.pi * freq / sampleRate
            return sin(phase) * sin(Double.pi * progress)  // 淡入淡出防爆音
        }
    }

    private func ensureStarted() -> Bool {
        if started { return true }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        do { try engine.start() } catch { return false }
        started = true
        return true
    }

    private func play(_ buffer: AVAudioPCMBuffer) {
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.scheduleBuffer(buffer, at: nil, options: [])
        if !player.isPlaying { player.play() }
    }
}
