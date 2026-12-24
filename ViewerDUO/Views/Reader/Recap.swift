import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// "What happened so far?", answered on the device by Apple's language model. Only the pages just before the open one are
/// used, so nothing that is still to come can slip in, and no word of the book leaves the device.
@MainActor
final class RecapWriter: ObservableObject {
    enum Phase: Equatable {
        case idle
        case working(Double)
        case done(String)
        case failed
    }

    @Published private(set) var phase: Phase = .idle
    private var task: Task<Void, Never>?
    /// The last answer, so opening the sheet twice does not ask twice.
    private static var kept: (key: String, text: String)?

    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    func write(from text: String, key: String) {
        if let kept = Self.kept, kept.key == key {
            phase = .done(kept.text)
            return
        }
        guard text.trimmingCharacters(in: .whitespacesAndNewlines).count > 80 else {
            phase = .failed
            return
        }
        phase = .working(0)
        task = Task { [weak self] in
            let answer = await Self.summarise(text) { p in self?.phase = .working(p) }
            guard let self, !Task.isCancelled else { return }
            if let answer {
                Self.kept = (key, answer)
                self.phase = .done(answer)
            } else {
                self.phase = .failed
            }
        }
    }

    /// Cuts at paragraph ends, so no piece is larger than the model can hold.
    nonisolated static func pieces(of text: String, limit: Int = 1500) -> [String] {
        var out: [String] = []
        var current = ""
        for line in text.split(separator: "\n") {
            var rest = Substring(line)
            while rest.count > limit {
                out.append(current + rest.prefix(limit - min(current.count, limit)))
                rest = rest.dropFirst(limit - min(current.count, limit))
                current = ""
            }
            if current.count + rest.count > limit {
                out.append(current)
                current = ""
            }
            current += rest + "\n"
        }
        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { out.append(current) }
        return out.filter { !$0.isEmpty }
    }

    private static func summarise(_ text: String, progress: @escaping (Double) -> Void) async -> String? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *) else { return nil }
        // Stories contain things a chat would refuse to talk about; retelling them is what this mode is for.
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let rules = L10n.t("""
        あなたは読書の手助けをします。渡された本文だけをもとに、起きた出来事と登場人物を短く日本語でまとめます。\
        本文に書かれていないことは書きません。この先の展開は予想しません。
        """, """
        You help a reader. Retell briefly what happened and who took part, using nothing but the text you are given. \
        Do not add anything that is not in it and do not guess what comes next.
        """)
        let parts = pieces(of: text)
        var notes: [String] = []
        for (i, part) in parts.enumerated() {
            if Task.isCancelled { return nil }
            let session = LanguageModelSession(model: model, instructions: rules)
            if let r = try? await session.respond(to: L10n.t("次の本文を3文以内でまとめてください。\n\n", "Summarise this text in at most three sentences.\n\n") + part) {
                notes.append(r.content)
            }
            progress(Double(i + 1) / Double(parts.count + 1))
        }
        guard !notes.isEmpty, !Task.isCancelled else { return nil }
        if notes.count == 1 { return notes[0].trimmingCharacters(in: .whitespacesAndNewlines) }
        let session = LanguageModelSession(model: model, instructions: rules)
        let ask = L10n.t("次のメモは本の続きもののまとめです。続きを読む人が思い出せるよう、順番どおりに5文以内の自然な文章にしてください。\n\n",
                         "These notes summarise consecutive parts of a book. Turn them, in order, into at most five flowing sentences that bring a returning reader back in.\n\n")
        let all = try? await session.respond(to: ask + notes.joined(separator: "\n"))
        return (all?.content ?? notes.joined(separator: "\n")).trimmingCharacters(in: .whitespacesAndNewlines)
        #else
        return nil
        #endif
    }
}

struct RecapSheet: View {
    @EnvironmentObject var settings: DuoSettings
    @Environment(\.dismiss) private var dismiss
    @StateObject private var writer = RecapWriter()
    let controller: CurlController
    let key: String

    var body: some View {
        let desk = settings.desk
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch writer.phase {
                    case .idle, .working:
                        waiting(desk)
                    case .done(let text):
                        Text(text).font(DuoFont.passage(17)).lineSpacing(8).textSelection(.enabled)
                        Text(L10n.t("端末の中のAIが、いま開いているページの少し前までをまとめました。誤りがあるかもしれません。本文は外部に送信されません。",
                                    "Written on this device from the pages just before the open one. It may contain mistakes. No text leaves the device."))
                            .font(DuoFont.caption(11)).foregroundStyle(.secondary)
                    case .failed:
                        Text(L10n.t("このあたりのあらすじは作れませんでした。", "There is no summary for this part.")).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(22)
            }
            .onDesk(desk)
            .navigationTitle(L10n.t("ここまでのあらすじ", "The story so far"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.done) { dismiss() } } }
        }
        .tint(desk.accent)
        .preferredColorScheme(desk.isDark ? .dark : .light)
        .presentationDetents([.medium, .large])
        .onAppear { controller.recentText(limit: 6000) { writer.write(from: $0, key: key) } }
        .onDisappear { writer.cancel() }
    }

    private func waiting(_ desk: DeskStyle) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "sparkles").font(.system(size: 34, weight: .light)).foregroundStyle(desk.accent)
                .symbolEffect(.pulse)
            if case .working(let p) = writer.phase { ProgressView(value: p).tint(desk.accent).frame(maxWidth: 220) }
            Text(L10n.t("読み返しています…", "Reading back…")).font(DuoFont.body(14)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 50)
    }
}
