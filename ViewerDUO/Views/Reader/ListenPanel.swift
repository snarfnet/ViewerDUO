import AVFoundation
import SwiftUI

/// Everything for tired eyes and busy hands: reading aloud, pages that turn themselves, background sound, a sleep timer.
struct ListenPanel: View {
    @EnvironmentObject var settings: DuoSettings
    @ObservedObject var reader: AutoReader
    @ObservedObject var ambient: AmbientPlayer
    @ObservedObject var sleep: SleepTimer
    let controller: CurlController
    let onSpeak: () -> Void
    let onTimer: (Int) -> Void
    let onSleepAtChapterEnd: () -> Void
    @State private var voices: [AVSpeechSynthesisVoice] = []

    var body: some View {
        let desk = settings.desk
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                speech(desk)
                group(L10n.autoTurn, "timer") { pace(desk) }
                group(L10n.t("環境音", "Background sound"), "speaker.wave.2") { sounds(desk) }
                group(L10n.t("おやすみタイマー", "Sleep timer"), "moon.zzz") { sleepChoices(desk) }
            }
            .padding(.horizontal, 18)
            .padding(.top, 26)
            .padding(.bottom, 20)
        }
        .tint(desk.accent)
        .preferredColorScheme(desk.isDark ? .dark : .light)
        .presentationDetents([.fraction(0.66), .large])
        .presentationDragIndicator(.visible)
        .deskPanel(desk)
        .onAppear(perform: findVoices)
    }

    private var tile: some View { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.primary.opacity(0.06)) }

    private func group<C: View>(_ title: String, _ symbol: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Label(title, systemImage: symbol).font(DuoFont.caption(13)).foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(tile)
    }

    // MARK: - Pages that turn themselves

    /// The time a page stays is the reader's to choose: a few usual ones to tap, and any other by the second.
    private func pace(_ desk: DeskStyle) -> some View {
        let turning: Bool = { if case .timer = reader.mode { return true } else { return false } }()
        let seconds = settings.autoTurnSeconds
        func change(_ way: Int) {
            settings.tap()
            settings.autoTurnSeconds = AutoPace.step(from: settings.autoTurnSeconds, by: way)
            reader.retime(TimeInterval(settings.autoTurnSeconds))
        }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    settings.tap()
                    if turning { reader.stop() } else { onTimer(seconds) }
                } label: {
                    Image(systemName: turning ? "stop.fill" : "play.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(desk.onAccent)
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(desk.accent))
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(turning ? L10n.stopAuto : L10n.startAuto)
                VStack(alignment: .leading, spacing: 2) {
                    Text(AutoPace.every(seconds)).font(DuoFont.title(17)).monospacedDigit().contentTransition(.numericText())
                    Text(L10n.paceHint).font(DuoFont.body(12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                // Held down, the buttons go on counting.
                HStack(spacing: 6) {
                    GlyphButton(desk: desk, systemName: "minus", label: L10n.paceShorter, size: 38) { change(-1) }
                        .disabled(seconds <= AutoPace.shortest)
                    GlyphButton(desk: desk, systemName: "plus", label: L10n.paceLonger, size: 38) { change(1) }
                        .disabled(seconds >= AutoPace.longest)
                }
                .buttonRepeatBehavior(.enabled)
            }
            HStack(spacing: 7) {
                ForEach(AutoPace.usual, id: \.self) { s in
                    let on = turning && seconds == s
                    Chip(desk: desk, title: L10n.t("\(s)秒", "\(s)s"), selected: on) {
                        settings.tap()
                        if on {
                            reader.stop()
                        } else {
                            settings.autoTurnSeconds = s
                            onTimer(s)
                        }
                    }
                }
            }
            // With the hand or without it: the pages turn either way, and the choice is made where they are set going.
            Toggle(isOn: Binding(get: { settings.turningHand }, set: { settings.tap(); settings.turningHand = $0 })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("手でめくる", "A hand turns the page")).font(DuoFont.body(15))
                    Text(L10n.handOrNot).font(DuoFont.body(12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Reading aloud

    private func speech(_ desk: DeskStyle) -> some View {
        let speaking = reader.mode == .speech
        return VStack(spacing: 14) {
            HStack(spacing: 14) {
                Button {
                    settings.tap()
                    if speaking { reader.togglePause() } else { onSpeak() }
                } label: {
                    Image(systemName: speaking && !reader.paused ? "pause.fill" : "play.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(desk.onAccent)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(desk.accent))
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(speaking && !reader.paused ? L10n.t("一時停止", "Pause") : L10n.t("読み上げ", "Read aloud"))
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("読み上げ", "Read aloud")).font(DuoFont.title(17))
                    Text(controller.supportsSpeech
                         ? L10n.t("読んでいる文が光り、ページも自動でめくれます。画面を消しても続きます。", "The sentence lights up and the pages turn along. It goes on with the screen off.")
                         : L10n.nothingToRead)
                        .font(DuoFont.body(12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if speaking {
                    GlyphButton(desk: desk, systemName: "stop.fill", label: L10n.stopAuto, size: 38) { settings.tap(); reader.stop() }
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "tortoise").foregroundStyle(.secondary)
                DeferredSlider(value: $settings.speechRate, range: 0.3...0.65, step: 0.01).accessibilityLabel(L10n.speechRate)
                Image(systemName: "hare").foregroundStyle(.secondary)
                if voices.count > 1 { voiceMenu(desk) }
            }
        }
        .padding(14)
        .background(tile)
        .disabled(!controller.supportsSpeech)
        .opacity(controller.supportsSpeech ? 1 : 0.55)
    }

    private func voiceMenu(_ desk: DeskStyle) -> some View {
        Menu {
            Picker(L10n.t("声", "Voice"), selection: $settings.voiceID) {
                Text(L10n.t("おまかせ", "Automatic")).tag(String?.none)
                ForEach(voices, id: \.identifier) { v in Text(Self.name(of: v)).tag(String?.some(v.identifier)) }
            }
        } label: {
            Image(systemName: "person.wave.2")
                .font(.system(size: 16, weight: .medium))
                .frame(width: 38, height: 34)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
        }
        .accessibilityLabel(L10n.t("声を選ぶ", "Choose a voice"))
    }

    private static func name(of v: AVSpeechSynthesisVoice) -> String {
        switch v.quality {
        case .premium: return v.name + L10n.t("（プレミアム）", " (Premium)")
        case .enhanced: return v.name + L10n.t("（拡張）", " (Enhanced)")
        default: return v.name
        }
    }

    /// Voices for the language of this very book, not of the device.
    private func findVoices() {
        controller.pageTexts(from: controller.page, count: 2) { pages in
            let text = pages.map(\.text).joined()
            guard !text.isEmpty else { return }
            voices = AutoReader.voices(for: AutoReader.language(of: text))
        }
    }

    // MARK: - Sound

    private func sounds(_ desk: DeskStyle) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(AmbientSound.allCases) { s in
                    let on = ambient.sound == s
                    Button {
                        settings.tap()
                        ambient.volume = settings.ambientVolume
                        ambient.toggle(s)
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: s.symbol)
                                .font(.system(size: 20, weight: .medium))
                                .symbolVariant(on ? .fill : .none)
                                .symbolEffect(.variableColor.iterative, isActive: on)
                                .frame(height: 24)
                            Text(s.name).font(DuoFont.caption(11)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .foregroundStyle(on ? desk.onAccent : Color.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? desk.accent : Color.primary.opacity(0.07)))
                    }
                    .buttonStyle(PressableStyle(scale: 0.94))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if ambient.sound != nil {
                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                    Slider(value: $settings.ambientVolume, in: 0.05...1).accessibilityLabel(L10n.t("環境音の大きさ", "Background sound volume"))
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: ambient.sound)
    }

    private func sleepChoices(_ desk: DeskStyle) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    Chip(desk: desk, title: L10n.off, selected: sleep.setting == .off) { settings.tap(); sleep.cancel() }
                    ForEach([15, 30, 60], id: \.self) { m in
                        Chip(desk: desk, title: L10n.t("\(m)分", "\(m) min"), selected: false) { settings.tap(); sleep.set(minutes: m) }
                    }
                    Chip(desk: desk, title: L10n.t("章の終わり", "End of chapter"), selected: sleep.setting == .chapterEnd) { settings.tap(); onSleepAtChapterEnd() }
                }
            }
            if case .at(let date) = sleep.setting {
                HStack(spacing: 4) {
                    Text(timerInterval: Date()...max(Date(), date), countsDown: true).monospacedDigit()
                    Text(L10n.t("で静かになります", "until it falls silent"))
                }
                .font(DuoFont.caption(12)).foregroundStyle(.secondary)
            }
        }
    }
}

/// Small controls that stay on the page while the book reads itself.
struct MiniPlayer: View {
    let desk: DeskStyle
    @ObservedObject var reader: AutoReader

    var body: some View {
        ReaderPill(desk: desk) {
            switch reader.mode {
            case .off: EmptyView()
            case .speech:
                PillButton(desk: desk, systemName: "backward.end.fill", label: L10n.t("前の文", "Previous sentence")) { reader.skip(-1) }
                PillButton(desk: desk, systemName: reader.paused ? "play.fill" : "pause.fill", label: reader.paused ? L10n.t("再開", "Resume") : L10n.t("一時停止", "Pause")) { reader.togglePause() }
                PillButton(desk: desk, systemName: "forward.end.fill", label: L10n.t("次の文", "Next sentence")) { reader.skip(1) }
            case .timer(let interval):
                Image(systemName: "timer").font(.system(size: 13, weight: .semibold)).padding(.leading, 8)
                Text(AutoPace.every(Int(interval))).monospacedDigit().padding(.trailing, 4)
                PillButton(desk: desk, systemName: reader.paused ? "play.fill" : "pause.fill", label: reader.paused ? L10n.t("再開", "Resume") : L10n.t("一時停止", "Pause")) { reader.togglePause() }
            }
            PillButton(desk: desk, systemName: "xmark", label: L10n.stopAuto) { reader.stop() }
        }
    }
}
