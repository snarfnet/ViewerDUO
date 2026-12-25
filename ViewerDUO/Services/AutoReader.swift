import AVFoundation
import Foundation
import MediaPlayer
import UIKit

/// Hands-free reading. Either reads the book aloud, lights up the sentence being read and turns the paper when the voice
/// reaches the next page, or turns a page every few seconds. Main thread only.
final class AutoReader: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    enum Mode: Equatable {
        case off
        case speech
        case timer(TimeInterval)
    }

    @Published private(set) var mode: Mode = .off
    @Published private(set) var paused = false
    /// AVSpeechUtterance rate (0...1, 0.5 is the system default).
    var rate: Float = AVSpeechUtteranceDefaultSpeechRate {
        didSet { if rate != oldValue { restartHere() } }
    }
    /// Identifier of the voice picked by the reader; nil takes the best one installed for the language of the book.
    var voiceID: String? {
        didSet { if voiceID != oldValue { restartHere() } }
    }
    /// Called when reading aloud finds no text at all (a scanned PDF, a picture book).
    var onNothingToRead: (() -> Void)?
    /// Shown on the lock screen.
    var title = ""
    var author = ""
    var cover: UIImage?
    /// The app is not on screen: pages change without being animated.
    var inBackground = false

    /// The words of one page inside the utterance.
    private struct Piece {
        let page: Int
        /// Number of the page's first character in the book's own counting (always 0 for a PDF, which counts per page).
        let base: Int
        /// Where the page begins inside the utterance (UTF-16).
        let start: Int
        /// Characters left out at its beginning because reading started further down.
        let skipped: Int
        let text: NSString
    }

    private weak var controller: CurlController?
    private let synth = AVSpeechSynthesizer()
    private var utterance: AVSpeechUtterance?
    private var pieces: [Piece] = []
    /// The word being spoken: its page's piece and the place in it.
    private var place: (piece: Piece, index: Int)?
    /// Set while the reader itself turns the page, so the move is not mistaken for the user's.
    private var turningForVoice = false
    /// Turned by hand while paused: go on from the open page.
    private var movedWhilePaused = false
    private var layoutSeen = 0
    private var emptyPagesInARow = 0
    private var token = 0
    private var timer: Timer?
    private var commands: [(MPRemoteCommand, Any)] = []
    private var observers: [NSObjectProtocol] = []

    private static let pagesPerChunk = 6

    override init() {
        super.init()
        synth.delegate = self
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            switch AVAudioSession.InterruptionType(rawValue: raw) {
            case .began: self?.pause()
            case .ended: if options.contains(.shouldResume) { self?.resume() }
            default: break
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            // Headphones pulled out: do not go on reading to the whole train.
            let raw = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            if AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable { self?.pause() }
        })
    }

    deinit {
        for o in observers { NotificationCenter.default.removeObserver(o) }
    }

    var isActive: Bool { mode != .off }

    // MARK: - Start / stop

    /// Starts at the open page, or at a character of a given page (counted from the start of that page).
    func startSpeech(controller c: CurlController, page: Int? = nil, index: Int = 0) {
        stop()
        controller = c
        layoutSeen = c.layoutCount
        mode = .speech
        emptyPagesInARow = 0
        SoundSession.update(speaking: true)
        connectRemote()
        speak(from: page ?? c.visiblePages.lowerBound, index: page == nil ? 0 : index)
    }

    func startTimer(controller c: CurlController, interval: TimeInterval) {
        stop()
        controller = c
        mode = .timer(interval)
        scheduleTimer(interval)
    }

    /// Another pace for pages that are turning already; the page that is open gets the whole of the new time.
    func retime(_ interval: TimeInterval) {
        guard case .timer = mode else { return }
        mode = .timer(interval)
        if !paused { scheduleTimer(interval) }
    }

    func stop() {
        token += 1
        timer?.invalidate()
        timer = nil
        let wasSpeaking = mode == .speech
        silence()
        pieces = []
        place = nil
        turningForVoice = false
        movedWhilePaused = false
        if paused { paused = false }
        if mode != .off { mode = .off }
        if wasSpeaking {
            controller?.clearSpoken()
            disconnectRemote()
            SoundSession.update(speaking: false)
        }
    }

    private func silence() {
        utterance = nil
        if synth.isSpeaking || synth.isPaused { synth.stopSpeaking(at: .immediate) }
    }

    func pause() {
        switch mode {
        case .off: return
        case .speech:
            guard !paused else { return }
            synth.pauseSpeaking(at: .word)
        case .timer:
            timer?.invalidate()
            timer = nil
        }
        paused = true
        updateNowPlaying()
    }

    func resume() {
        guard paused else { return }
        paused = false
        switch mode {
        case .off: return
        case .timer(let interval): scheduleTimer(interval)
        case .speech:
            if movedWhilePaused, let c = controller {
                movedWhilePaused = false
                restart(at: c.visiblePages.lowerBound, index: 0)
            } else if !synth.continueSpeaking() {
                restartHere()
            }
        }
        updateNowPlaying()
    }

    func togglePause() { paused ? resume() : pause() }

    // MARK: - Following the reader

    /// The reader's page changed (a turn, a jump, or a re-layout).
    func controllerMoved() {
        // @Published fires before the controller has stored the new page; look once it has.
        DispatchQueue.main.async { [weak self] in self?.handleMove() }
    }

    private func handleMove() {
        guard let c = controller else { return }
        switch mode {
        case .off:
            return
        case .timer(let interval):
            // Give every page the full interval, even after the reader turned one by hand.
            if !paused { scheduleTimer(interval) }
        case .speech:
            let relaid = layoutSeen != c.layoutCount
            layoutSeen = c.layoutCount
            if turningForVoice || relaid {
                turningForVoice = false
                if let p = currentPage(c) { follow(page: p) }
                return
            }
            guard let p = currentPage(c), !c.visiblePages.contains(p) else { return }
            // The reader moved somewhere else: read from there.
            if paused { movedWhilePaused = true } else { restart(at: c.visiblePages.lowerBound, index: 0) }
        }
    }

    /// The page the voice is on, worked out afresh because a new type size changes page numbers.
    private func currentPage(_ c: CurlController) -> Int? {
        guard let place else { return nil }
        return page(of: place.piece, index: place.index, c)
    }

    private func page(of piece: Piece, index: Int, _ c: CurlController) -> Int {
        c.sourceIsReflowable ? c.page(forOffset: piece.base + index) : piece.page
    }

    // MARK: - Timer

    private func scheduleTimer(_ interval: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.timerFired()
        }
    }

    private func timerFired() {
        guard let c = controller else { stop(); return }
        // Nobody wants the page to run away while selecting words or looking through the glass.
        if c.isLoading || c.isTurning || c.ink.selection != nil || c.ink.lens != nil { return }
        guard c.nextPageAvailable() else { stop(); return }
        _ = c.turn(direction: 1)
    }

    // MARK: - Speech

    private func restart(at page: Int, index: Int) {
        guard mode == .speech else { return }
        token += 1
        silence()
        place = nil
        if paused { paused = false }
        speak(from: page, index: index)
    }

    /// Starts the current sentence again, for a new speed or voice.
    private func restartHere() {
        guard mode == .speech, !paused, let c = controller, let place else { return }
        let s = PageTextMap.sentence(in: place.piece.text, at: place.index)
        go(to: place.piece, index: s.location, c)
    }

    private func go(to piece: Piece, index: Int, _ c: CurlController) {
        if c.sourceIsReflowable {
            let offset = piece.base + index
            let p = c.page(forOffset: offset)
            restart(at: p, index: offset - c.offset(forPage: p))
        } else {
            restart(at: piece.page, index: index)
        }
    }

    /// One sentence forward or back.
    func skip(_ direction: Int) {
        guard mode == .speech, let c = controller, let place else { return }
        let text = place.piece.text
        let s = PageTextMap.sentence(in: text, at: place.index)
        if direction > 0 {
            var next = s.location + s.length
            while next < text.length, CharacterSet.whitespacesAndNewlines.contains(UnicodeScalar(text.character(at: next)) ?? "a") { next += 1 }
            if next < text.length { go(to: place.piece, index: next, c) } else { restart(at: page(of: place.piece, index: place.index, c) + 1, index: 0) }
            return
        }
        // Early in a sentence "back" means the one before it.
        if place.index - s.location > 14 { go(to: place.piece, index: s.location, c); return }
        var before = s.location - 1
        while before >= 0, CharacterSet.whitespacesAndNewlines.contains(UnicodeScalar(text.character(at: before)) ?? "a") { before -= 1 }
        if before >= 0 {
            go(to: place.piece, index: PageTextMap.sentence(in: text, at: before).location, c)
        } else {
            restart(at: max(0, page(of: place.piece, index: place.index, c) - 1), index: 0)
        }
    }

    private func speak(from page: Int, index: Int) {
        guard let c = controller, mode == .speech else { return }
        token += 1
        let tk = token
        c.pageTexts(from: page, count: Self.pagesPerChunk) { [weak self] pages in
            guard let self, tk == self.token, self.mode == .speech else { return }
            guard let last = pages.last else {
                self.stop()   // end of the book
                return
            }
            let separator = c.sourceIsReflowable ? "" : "\n"
            var text = ""
            var pieces: [Piece] = []
            for (k, p) in pages.enumerated() {
                let whole = p.text as NSString
                let skip = k == 0 ? min(max(0, index), whole.length) : 0
                let part = whole.substring(from: skip)
                if !text.isEmpty, !part.isEmpty { text += separator }
                pieces.append(Piece(page: p.page, base: p.base, start: (text as NSString).length, skipped: skip, text: whole))
                text += part
            }
            self.pieces = pieces
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                // Picture pages: nothing to say. Skip ahead, but give up on a book without any text.
                self.emptyPagesInARow += pages.count
                if self.emptyPagesInARow >= 30 || last.page + 1 >= c.pageCount {
                    let callback = self.emptyPagesInARow >= min(30, c.pageCount) ? self.onNothingToRead : nil
                    self.stop()
                    callback?()
                } else {
                    self.speak(from: last.page + 1, index: 0)
                }
                return
            }
            self.emptyPagesInARow = 0
            let u = AVSpeechUtterance(string: text)
            u.rate = min(max(self.rate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
            u.voice = self.voice(for: text)
            self.utterance = u
            self.synth.speak(u)
            self.updateNowPlaying()
        }
    }

    // MARK: - Voices

    /// Japanese text gets a Japanese voice whatever the device language is; anything else uses the system voice.
    static func language(of text: String) -> String {
        let japanese = text.unicodeScalars.prefix(600).contains { s in
            (0x3040...0x30FF).contains(s.value) || (0x4E00...0x9FFF).contains(s.value)
        }
        return japanese ? "ja-JP" : AVSpeechSynthesisVoice.currentLanguageCode()
    }

    /// Installed voices for a language, the most natural ones first.
    static func voices(for language: String) -> [AVSpeechSynthesisVoice] {
        let prefix = String(language.prefix(2))
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(prefix) && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { a, b in
                if a.quality != b.quality { return a.quality.rawValue > b.quality.rawValue }
                if (a.language == language) != (b.language == language) { return a.language == language }
                return a.name < b.name
            }
    }

    private func voice(for text: String) -> AVSpeechSynthesisVoice? {
        let language = Self.language(of: text)
        if let voiceID, let v = AVSpeechSynthesisVoice(identifier: voiceID), v.language.hasPrefix(String(language.prefix(2))) { return v }
        // A downloaded enhanced or premium voice sounds far better than the built-in one.
        if let best = Self.voices(for: language).first, best.quality != .default { return best }
        return AVSpeechSynthesisVoice(language: language)
    }

    // MARK: - Voice to page

    /// Keeps the open pages in step with the voice.
    private func follow(page p: Int) {
        guard let c = controller, mode == .speech else { return }
        let visible = c.visiblePages
        guard !visible.contains(p), !c.isLoading else { return }
        if inBackground {
            turningForVoice = true
            c.goTo(page: p)
            return
        }
        guard !c.isTurning else { return }
        turningForVoice = true
        if p < visible.lowerBound || p > visible.upperBound + 2 {
            c.goTo(page: p)
        } else if !c.turn(direction: 1) {
            turningForVoice = false
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange,
                           utterance spoken: AVSpeechUtterance) {
        let location = characterRange.location
        DispatchQueue.main.async { [weak self] in
            guard let self, spoken === self.utterance, let c = self.controller,
                  let piece = self.pieces.last(where: { $0.start <= location }), piece.text.length > 0 else { return }
            let i = min(location - piece.start + piece.skipped, piece.text.length - 1)
            self.place = (piece, i)
            let p = self.page(of: piece, index: i, c)
            self.follow(page: p)
            let s = PageTextMap.sentence(in: piece.text, at: i)
            c.showSpoken(NSRange(location: piece.base + s.location, length: s.length), page: p)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish spoken: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let self, spoken === self.utterance, self.mode == .speech, let c = self.controller, let last = self.pieces.last else { return }
            if c.sourceIsReflowable {
                // Count on in characters: the pages may have been numbered anew since this stretch began.
                let end = last.base + last.text.length
                let p = c.page(forOffset: end)
                let index = end - c.offset(forPage: p)
                if p >= c.pageCount - 1, index > 0 { self.stop() } else { self.speak(from: p, index: index) }
            } else if last.page + 1 >= c.pageCount {
                self.stop()
            } else {
                self.speak(from: last.page + 1, index: 0)
            }
        }
    }

    // MARK: - Lock screen

    private func connectRemote() {
        disconnectRemote()
        let center = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ run: @escaping (AutoReader) -> Void) {
            command.isEnabled = true
            commands.append((command, command.addTarget { [weak self] _ in
                guard let self, self.mode == .speech else { return .noActionableNowPlayingItem }
                run(self)
                return .success
            }))
        }
        on(center.playCommand) { $0.resume() }
        on(center.pauseCommand) { $0.pause() }
        on(center.togglePlayPauseCommand) { $0.togglePause() }
        on(center.nextTrackCommand) { $0.skip(1) }
        on(center.previousTrackCommand) { $0.skip(-1) }
        updateNowPlaying()
    }

    private func disconnectRemote() {
        for (command, target) in commands { command.removeTarget(target) }
        commands = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func updateNowPlaying() {
        guard mode == .speech else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: author,
            MPNowPlayingInfoPropertyPlaybackRate: paused ? 0.0 : 1.0,
        ]
        if let cover {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: cover.size) { _ in cover }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
