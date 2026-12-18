// 改动记录：2026-12-18 新增背景音乐（AVAudioEngine 程序合成轻快循环：
//             五声音阶旋律 + C-Am-F-G 和弦琶音伴奏 + 低音，音量低不抢声效；
//             开关与音效分开、UserDefaults 记住，进游戏自动播、退后台暂停）
import AVFoundation
import Foundation

/// 背景音乐：预先合成一整段无缝循环 buffer（8 小节，约 17 秒），
/// 用 AVAudioPlayerNode 的 .loops 模式循环播放，无外部音频文件。
final class MusicEngine {
    static let shared = MusicEngine()

    /// 音乐开关（与音效开关分开），默认开。
    var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "match3Music") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "match3Music")
            if newValue { start() } else { stop() }
        }
    }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var loopBuffer: AVAudioPCMBuffer?
    private var engineStarted = false
    private var isPlaying = false
    private var hasScheduledLoop = false

    private init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        player.volume = 0.85
    }

    /// 进游戏/回前台时调用：开关开着才播。
    func start() {
        guard isEnabled, !isPlaying else { return }
        if !engineStarted {
            try? AVAudioSession.sharedInstance().setCategory(
                .ambient, mode: .default, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            do { try engine.start() } catch { return }
            engineStarted = true
        }
        if loopBuffer == nil {
            loopBuffer = Self.makeLoopBuffer(format: format)
        }
        guard let loopBuffer else { return }
        if !hasScheduledLoop {
            player.scheduleBuffer(loopBuffer, at: nil, options: [.loops])
            hasScheduledLoop = true
        }
        player.play()
        isPlaying = true
    }

    /// 退到后台时暂停（保留位置，回前台续播）。
    func pause() {
        guard isPlaying else { return }
        player.pause()
        isPlaying = false
    }

    /// 关开关时彻底停并清掉已排队的循环。
    func stop() {
        player.stop()
        isPlaying = false
        hasScheduledLoop = false
    }

    // MARK: - 旋律合成

    /// 8 小节循环：112 BPM，4/4 拍，和弦 C-Am-F-G 各 2 小节。
    /// 旋律走 C 大调五声音阶（C D E G A），木琴音色；伴奏为和弦琶音+根音低音。
    private static func makeLoopBuffer(format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let sampleRate = format.sampleRate
        let beat = 60.0 / 112.0            // 每拍秒数
        let bar = beat * 4
        let totalDuration = bar * 8
        let frames = AVAudioFrameCount(sampleRate * totalDuration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        for i in 0..<Int(frames) { data[i] = 0 }

        // 把一个音符叠加进 buffer，尾巴越过循环末尾时绕回开头，保证无缝。
        func addNote(start: Double, duration: Double, midi: Double,
                     gain: Double, decay: Double, brightness: Double) {
            let freq = 440.0 * pow(2.0, (midi - 69.0) / 12.0)
            let startFrame = Int(start * sampleRate)
            let noteFrames = Int(duration * sampleRate)
            for i in 0..<noteFrames {
                let t = Double(i) / sampleRate
                let attack = min(t / 0.005, 1.0)
                let envelope = attack * exp(-t * decay)
                let wave = sin(2 * Double.pi * freq * t)
                    + brightness * sin(2 * Double.pi * freq * 2 * t) * exp(-t * decay * 2.2)
                    + brightness * 0.4 * sin(2 * Double.pi * freq * 4 * t) * exp(-t * decay * 4.0)
                let index = (startFrame + i) % Int(frames)
                data[index] += Float(wave * envelope * gain)
            }
        }

        // 和弦进行（根音 MIDI、和弦音 MIDI）：C / Am / F / G
        let chords: [(root: Double, tones: [Double])] = [
            (48, [60, 64, 67]),   // C
            (45, [57, 60, 64]),   // Am
            (41, [53, 57, 60]),   // F
            (43, [55, 59, 62]),   // G
        ]

        // 旋律：每小节 8 个八分音符，0 表示休止。五声音阶音高（MIDI）。
        // C5=72 D5=74 E5=76 G5=79 A5=81 C6=84
        let melody: [[Double]] = [
            [76, 0, 79, 81, 79, 0, 76, 74],   // C
            [72, 0, 74, 76, 74, 0, 72, 0],
            [76, 0, 79, 81, 84, 0, 81, 79],   // Am
            [81, 0, 79, 76, 74, 0, 76, 0],
            [77, 0, 81, 79, 76, 0, 74, 76],   // F（77=F5 点缀）
            [72, 0, 74, 76, 79, 0, 76, 0],
            [74, 0, 79, 81, 79, 0, 76, 74],   // G
            [72, 0, 0, 74, 76, 0, 0, 0],
        ]

        for barIndex in 0..<8 {
            let barStart = Double(barIndex) * bar
            let chord = chords[barIndex / 2]

            // 低音：每小节第 1、3 拍根音，圆润正弦。
            for beatIndex in [0, 2] {
                addNote(start: barStart + Double(beatIndex) * beat,
                        duration: beat * 1.8, midi: chord.root,
                        gain: 0.16, decay: 2.6, brightness: 0.15)
            }
            // 和弦琶音：八分音符轮转和弦音，音量压低作铺底。
            for step in 0..<8 {
                let tone = chord.tones[step % chord.tones.count]
                    + (step >= 6 ? 12 : 0)
                addNote(start: barStart + Double(step) * beat / 2,
                        duration: beat * 0.9, midi: tone,
                        gain: 0.045, decay: 5.0, brightness: 0.25)
            }
            // 旋律：木琴音色，音量克制不抢消除声效。
            for (step, midi) in melody[barIndex].enumerated() where midi > 0 {
                addNote(start: barStart + Double(step) * beat / 2,
                        duration: beat * 1.1, midi: midi,
                        gain: 0.13, decay: 4.2, brightness: 0.30)
            }
            // 轻沙锤：每拍后半拍一记极轻噪声，带一点律动。
            for beatIndex in 0..<4 {
                addShaker(data: data, frames: Int(frames), sampleRate: sampleRate,
                          start: barStart + (Double(beatIndex) + 0.5) * beat,
                          seed: UInt64(barIndex * 4 + beatIndex + 1))
            }
        }

        // 整体限幅，防叠加削波。
        for i in 0..<Int(frames) {
            data[i] = max(-0.9, min(0.9, data[i]))
        }
        return buffer
    }

    /// 极轻的沙锤噪声（确定性伪随机，循环每次一致）。
    private static func addShaker(data: UnsafeMutablePointer<Float>, frames: Int,
                                  sampleRate: Double, start: Double, seed: UInt64) {
        var state = seed &* 6364136223846793005 &+ 1442695040888963407
        let startFrame = Int(start * sampleRate)
        let noteFrames = Int(0.05 * sampleRate)
        var previous: Double = 0
        for i in 0..<noteFrames {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let noise = Double(Int64(bitPattern: state >> 11)) / Double(Int64.max)
            let t = Double(i) / sampleRate
            // 一阶高通让噪声变「沙」而不是「轰」。
            let highPassed = noise - previous * 0.72
            previous = noise
            let index = (startFrame + i) % frames
            data[index] += Float(highPassed * exp(-t * 90) * 0.018)
        }
    }
}
