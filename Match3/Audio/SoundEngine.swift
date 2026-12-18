// 改动记录：2026-12-18 新增消除声效（AVAudioEngine 程序合成，无外部音频文件）
import AVFoundation
import Foundation

/// 合成音效：选中/交换/消除 pop（连锁音高递增）/无效/结束。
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

    private init() {
        for _ in 0..<6 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            players.append(player)
        }
    }

    func select() { tone(from: 660, to: 880, duration: 0.08, volume: 0.25) }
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

    private func tone(from startFreq: Double, to endFreq: Double,
                      duration: Double, volume: Float) {
        guard !isMuted else { return }
        if !started {
            try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
            do { try engine.start() } catch { return }
            started = true
        }
        let sampleRate = format.sampleRate
        let frames = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let data = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = frames
        var phase = 0.0
        for i in 0..<Int(frames) {
            let t = Double(i) / sampleRate
            let progress = Double(i) / Double(frames)
            let freq = startFreq + (endFreq - startFreq) * progress
            phase += 2 * Double.pi * freq / sampleRate
            let envelope = sin(Double.pi * progress)  // 淡入淡出防爆音
            data[i] = Float(sin(phase) * envelope) * volume
            _ = t
        }
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.scheduleBuffer(buffer, at: nil, options: [])
        if !player.isPlaying { player.play() }
    }
}
