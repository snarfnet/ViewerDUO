import AVFoundation
import Foundation

/// Who is making sound right now decides how the app shares the speaker with other apps.
enum SoundSession {
    private static var speaking = false
    private static var ambient = false

    /// Reading aloud takes over like an audiobook, with controls on the lock screen. Background sound alone
    /// mixes with whatever else is playing.
    static func update(speaking newSpeaking: Bool? = nil, ambient newAmbient: Bool? = nil) {
        let before = (speaking, ambient)
        if let newSpeaking { speaking = newSpeaking }
        if let newAmbient { ambient = newAmbient }
        guard before != (speaking, ambient) else { return }
        let session = AVAudioSession.sharedInstance()
        if speaking {
            try? session.setCategory(.playback, mode: .spokenAudio, options: [])
            try? session.setActive(true)
        } else if ambient {
            try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? session.setActive(true)
        } else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

/// Plays one of the calculated sounds in an endless loop. Main thread only.
final class AmbientPlayer: ObservableObject {
    static let shared = AmbientPlayer()

    @Published private(set) var sound: AmbientSound?
    var volume: Double = 0.5 { didSet { if sound != nil { node.volume = level } } }

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var attached = false
    private var buffers: [AmbientSound: AVAudioPCMBuffer] = [:]
    private var fade: Timer?
    private var observers: [NSObjectProtocol] = []

    /// Loudness is heard in steps, not in volts; squaring makes the slider feel even.
    private var level: Float { Float(volume * volume) * 1.6 }

    private init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            // Headphones came or went and the engine stopped itself.
            self?.resume()
        })
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ?? 0
            if AVAudioSession.InterruptionType(rawValue: raw) == .ended { self?.resume() }
        })
    }

    func toggle(_ s: AmbientSound) {
        if sound == s { stop() } else { play(s) }
    }

    func play(_ s: AmbientSound) {
        sound = s
        if let buffer = buffers[s] {
            start(buffer)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let buffer = Self.buffer(from: AmbientSynth.make(s))
            DispatchQueue.main.async { [weak self] in
                guard let self, let buffer else { return }
                self.buffers[s] = buffer
                // Another sound may have been picked, or none, while this one was being made.
                if self.sound == s { self.start(buffer) }
            }
        }
    }

    func stop(over seconds: Double = 0.7) {
        guard sound != nil else { return }
        sound = nil
        ramp(to: 0, over: seconds) { [weak self] in
            guard let self, self.sound == nil else { return }
            self.node.stop()
            self.engine.stop()
            SoundSession.update(ambient: false)
        }
    }

    private static func buffer(from loop: AmbientLoop) -> AVAudioPCMBuffer? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: loop.sampleRate, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(loop.left.count)),
              let data = buffer.floatChannelData else { return nil }
        buffer.frameLength = buffer.frameCapacity
        loop.left.withUnsafeBufferPointer { data[0].update(from: $0.baseAddress!, count: loop.left.count) }
        loop.right.withUnsafeBufferPointer { data[1].update(from: $0.baseAddress!, count: loop.right.count) }
        return buffer
    }

    private func start(_ buffer: AVAudioPCMBuffer) {
        SoundSession.update(ambient: true)
        if !attached {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: buffer.format)
            attached = true
        }
        node.stop()
        node.volume = 0
        node.scheduleBuffer(buffer, at: nil, options: .loops)
        guard engine.isRunning || (try? engine.start()) != nil else {
            sound = nil
            SoundSession.update(ambient: false)
            return
        }
        node.play()
        ramp(to: level, over: 1.4)
    }

    private func resume() {
        guard let s = sound, let buffer = buffers[s] else { return }
        start(buffer)
    }

    private func ramp(to target: Float, over seconds: Double, then done: (() -> Void)? = nil) {
        fade?.invalidate()
        let from = node.volume, begin = Date()
        fade = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let x = min(1, Date().timeIntervalSince(begin) / max(0.05, seconds))
            self.node.volume = from + (target - from) * Float(x)
            if x >= 1 {
                t.invalidate()
                done?()
            }
        }
    }
}

/// Lets the book fall silent after a while, for reading in bed.
final class SleepTimer: ObservableObject {
    enum Setting: Equatable {
        case off
        case at(Date)
        case chapterEnd
    }

    @Published private(set) var setting: Setting = .off
    var onFire: (() -> Void)?
    private var work: DispatchWorkItem?

    func set(minutes: Int) {
        cancel()
        setting = .at(Date().addingTimeInterval(Double(minutes) * 60))
        let w = DispatchWorkItem { [weak self] in self?.fire() }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(minutes * 60), execute: w)
    }

    func setChapterEnd() {
        cancel()
        setting = .chapterEnd
    }

    func cancel() {
        work?.cancel()
        work = nil
        if setting != .off { setting = .off }
    }

    func fire() {
        cancel()
        onFire?()
    }
}
