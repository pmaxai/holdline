import AVFoundation
import UIKit

/// Haptics for upgrades, boss arrivals and new records.
@MainActor
final class Haptics {
    var enabled = true
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let notification = UINotificationFeedbackGenerator()

    func upgrade() {
        guard enabled else { return }
        light.impactOccurred()
    }

    func boss() {
        guard enabled else { return }
        medium.impactOccurred()
    }

    func record() {
        guard enabled else { return }
        notification.notificationOccurred(.success)
    }

    func warning() {
        guard enabled else { return }
        notification.notificationOccurred(.warning)
    }
}

/// All sounds are synthesized at launch, so the game ships no audio files and
/// needs no sound licences. The `.ambient` session respects the silent switch.
@MainActor
final class AudioEngine {
    enum Effect: CaseIterable {
        case spawn, hit, waveCleared, bossAlarm, upgrade, barrage, defeat
    }

    var soundEnabled = true { didSet { if !soundEnabled { stopEffects() } } }
    var musicEnabled = true { didSet { updateMusic() } }

    private let engine = AVAudioEngine()
    private let format: AVAudioFormat
    private var effectPlayers: [AVAudioPlayerNode] = []
    private let musicPlayer = AVAudioPlayerNode()
    private var buffers: [Effect: AVAudioPCMBuffer] = [:]
    private var musicBuffer: AVAudioPCMBuffer?
    private var nextPlayer = 0
    private var lastPlayed: [Effect: CFTimeInterval] = [:]
    private var started = false
    private var musicPlaying = false
    private let sampleRate = 44_100.0

    init() {
        format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
    }

    func start() {
        guard !started else { return }
        started = true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        for effect in Effect.allCases { buffers[effect] = makeBuffer(effect) }
        musicBuffer = makeMusic()
        for _ in 0..<6 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            effectPlayers.append(player)
        }
        engine.attach(musicPlayer)
        engine.connect(musicPlayer, to: engine.mainMixerNode, format: format)
        musicPlayer.volume = 0.32
        engine.mainMixerNode.outputVolume = 0.9
        do {
            try engine.start()
        } catch {
            started = false
            return
        }
        updateMusic()
    }

    func resume() {
        guard started else { return start() }
        if !engine.isRunning { try? engine.start() }
        musicPlaying = false
        updateMusic()
    }

    func play(_ effect: Effect) {
        guard soundEnabled, started, engine.isRunning, let buffer = buffers[effect] else { return }
        let now = CACurrentMediaTime()
        let minimumGap: CFTimeInterval = effect == .hit ? 0.07 : (effect == .spawn ? 0.12 : 0.05)
        if let last = lastPlayed[effect], now - last < minimumGap { return }
        lastPlayed[effect] = now
        let player = effectPlayers[nextPlayer]
        nextPlayer = (nextPlayer + 1) % effectPlayers.count
        player.stop()
        player.volume = effect == .hit ? 0.35 : 0.8
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        player.play()
    }

    private func stopEffects() {
        effectPlayers.forEach { $0.stop() }
    }

    private func updateMusic() {
        guard started, let musicBuffer else { return }
        if musicEnabled, !musicPlaying {
            musicPlayer.scheduleBuffer(musicBuffer, at: nil, options: [.loops], completionHandler: nil)
            musicPlayer.play()
            musicPlaying = true
        } else if !musicEnabled, musicPlaying {
            musicPlayer.stop()
            musicPlaying = false
        }
    }

    // MARK: - Synthesis

    private func buffer(seconds: Double, _ sample: (Double) -> Double) -> AVAudioPCMBuffer {
        let frames = AVAudioFrameCount(seconds * sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let data = buffer.floatChannelData![0]
        for index in 0..<Int(frames) {
            data[index] = Float(max(-1, min(1, sample(Double(index) / sampleRate))))
        }
        return buffer
    }

    private func envelope(_ t: Double, attack: Double, length: Double) -> Double {
        if t < attack { return t / attack }
        return max(0, 1 - (t - attack) / max(0.001, length - attack))
    }

    private func makeBuffer(_ effect: Effect) -> AVAudioPCMBuffer {
        var noise = SplitNoise(seed: 7)
        switch effect {
        case .spawn:
            return buffer(seconds: 0.07) { t in
                let f = 620 + 900 * t / 0.07
                return 0.22 * sin(2 * .pi * f * t) * self.envelope(t, attack: 0.005, length: 0.07)
            }
        case .hit:
            return buffer(seconds: 0.035) { t in
                0.35 * noise.next() * self.envelope(t, attack: 0.001, length: 0.035)
            }
        case .waveCleared:
            return buffer(seconds: 0.36) { t in
                let note = t < 0.14 ? 523.25 : 783.99
                let local = t < 0.14 ? t : t - 0.14
                let length = t < 0.14 ? 0.14 : 0.22
                return 0.3 * (sin(2 * .pi * note * t) + 0.3 * sin(4 * .pi * note * t))
                    * self.envelope(local, attack: 0.004, length: length)
            }
        case .bossAlarm:
            return buffer(seconds: 0.62) { t in
                let pulse = (t.truncatingRemainder(dividingBy: 0.31)) < 0.22 ? 1.0 : 0.0
                let wave = sin(2 * .pi * 110 * t) > 0 ? 1.0 : -1.0
                return 0.18 * wave * pulse * (1 - t / 0.7)
            }
        case .upgrade:
            return buffer(seconds: 0.12) { t in
                0.3 * sin(2 * .pi * 880 * t) * exp(-t * 30)
            }
        case .barrage:
            return buffer(seconds: 0.4) { t in
                let boom = sin(2 * .pi * (90 - 60 * t) * t) * exp(-t * 9)
                return 0.5 * boom + 0.25 * noise.next() * exp(-t * 14)
            }
        case .defeat:
            return buffer(seconds: 0.8) { t in
                let f = 330 - 180 * t
                return 0.28 * sin(2 * .pi * f * t) * self.envelope(t, attack: 0.01, length: 0.8)
            }
        }
    }

    /// A calm 16-second loop: soft pads over Am – F – C – G with a slow arpeggio.
    private func makeMusic() -> AVAudioPCMBuffer {
        let chords: [[Double]] = [
            [220.00, 261.63, 329.63],
            [174.61, 220.00, 261.63],
            [196.00, 261.63, 329.63],
            [196.00, 246.94, 293.66],
        ]
        let chordLength = 4.0
        let total = chordLength * Double(chords.count)
        return buffer(seconds: total) { t in
            let index = min(chords.count - 1, Int(t / chordLength))
            let local = t - Double(index) * chordLength
            let fade = min(1, local / 0.8) * min(1, (chordLength - local) / 0.8)
            var pad = 0.0
            for note in chords[index] {
                pad += sin(2 * .pi * note * t) + 0.25 * sin(2 * .pi * note * 2 * t)
            }
            pad *= 0.05 * (0.6 + 0.4 * fade)
            let step = Int(local / 0.5)
            let arpNote = chords[index][step % 3] * 2
            let arpLocal = local.truncatingRemainder(dividingBy: 0.5)
            let arp = 0.06 * sin(2 * .pi * arpNote * t) * exp(-arpLocal * 6)
            return pad + arp
        }
    }
}

/// Deterministic white noise for synthesized effects.
private struct SplitNoise {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(Int64(bitPattern: state >> 1) % 2_000_000) / 1_000_000 - 1
    }
}
