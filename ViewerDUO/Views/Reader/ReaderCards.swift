import SwiftUI

/// What fingers can do on the page, shown once and from the menu.
struct GestureGuide: View {
    let desk: DeskStyle
    let slide: Bool
    let onClose: () -> Void
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var rows: [(symbol: String, title: String, detail: String)] {
        [
            ("hand.draw", slide ? L10n.t("なぞって、送る", "Swipe to slide") : L10n.t("なぞって、めくる", "Drag to turn"),
             L10n.t("端を軽くたたいても次のページへ", "Or tap an edge for the next page")),
            ("book.pages", L10n.t("めくった指を、そのまま", "Turn a page and stay"),
             L10n.t("離すまで、パラパラと先へめくれます", "More pages follow until you lift your finger")),
            ("hand.tap", L10n.t("真ん中をたたく", "Tap the middle"), L10n.t("目次・見た目・読み上げなどの操作を表示", "Shows contents, look, listening and more")),
            ("highlighter", L10n.t("文字を長押し", "Touch and hold words"), L10n.t("マーカー、メモ、辞書、翻訳、一節カード", "Marker, notes, dictionary, translation, quote cards")),
            ("magnifyingglass", L10n.t("絵を長押し", "Touch and hold a picture"), L10n.t("虫めがねで細部をのぞく", "A magnifying glass for the details")),
            ("arrow.up.left.and.arrow.down.right", L10n.t("2本の指で広げる・つまむ", "Spread or pinch"), L10n.t("広げると拡大、つまむとページ一覧", "Spread to zoom, pinch to see all pages")),
        ]
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea().onTapGesture(perform: onClose)
            // A phone lying on its side has to scroll.
            ViewThatFits(in: .vertical) {
                card
                ScrollView { card }.scrollIndicators(.hidden)
            }
        }
        .onAppear { shown = true }
        .accessibilityAddTraits(.isModal)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L10n.t("操作のしかた", "Gestures")).font(DuoFont.title(20)).foregroundStyle(desk.ink)
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                HStack(spacing: 14) {
                    Image(systemName: row.symbol)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(desk.accent)
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(desk.ink.opacity(0.09)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title).font(DuoFont.title(15)).foregroundStyle(desk.ink)
                        Text(row.detail).font(DuoFont.body(12.5)).foregroundStyle(desk.ink.opacity(0.72)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .opacity(shown ? 1 : 0)
                .offset(y: shown || reduceMotion ? 0 : 12)
                .animation(.spring(response: 0.5, dampingFraction: 0.85).delay(Double(i) * 0.07), value: shown)
            }
            Button(action: onClose) {
                Text(L10n.t("読みはじめる", "Start reading"))
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(desk.onAccent)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(Capsule().fill(desk.accent))
            }
            .buttonStyle(PressableStyle(scale: 0.97))
        }
        .padding(24)
        .frame(maxWidth: 400)
        .deskGlass(desk, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .padding(20)
    }
}

/// A red seal, pressed onto a finished book.
struct FinishedSeal: View {
    var size: CGFloat = 92

    var body: some View {
        let red = Color(red: 0.76, green: 0.16, blue: 0.13)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.13, style: .continuous).fill(red)
            RoundedRectangle(cornerRadius: size * 0.09, style: .continuous).strokeBorder(.white.opacity(0.85), lineWidth: max(0.8, size * 0.024)).padding(size * 0.07)
            if L10n.isJa {
                VStack(spacing: -size * 0.03) {
                    Text("読")
                    Text("了")
                }
                .font(.custom("HiraMinProN-W6", size: size * 0.36))
            } else {
                Text("FIN").font(.system(size: size * 0.32, weight: .bold, design: .serif)).tracking(1)
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .rotationEffect(.degrees(-7))
        .accessibilityLabel(L10n.t("読了", "Finished"))
    }
}

/// The last page has been reached.
struct FinishedCard: View {
    let desk: DeskStyle
    let book: Book
    /// The volume after this one.
    let next: Book?
    let coverVersion: Int
    /// The classics that are on the shelf already.
    let owned: Set<String>
    let onNext: (Book) -> Void
    /// Fetches a work and goes on with it.
    let onFetch: (Classic) -> Void
    let onShelf: () -> Void
    let onClose: () -> Void
    @State private var pressed = false
    /// The part after this one, which is not on the shelf yet.
    @State private var part: Classic?
    @State private var invitation: Opening?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var facts: [(String, String)] {
        var out: [(String, String)] = []
        if book.readingSeconds >= 60 { out.append((L10n.duration(book.readingSeconds), L10n.t("読書時間", "reading time"))) }
        out.append(("\(book.pageCount)", L10n.t("ページ", "pages")))
        if let n = book.highlights?.count, n > 0 { out.append(("\(n)", L10n.t("マーカー", "marks"))) }
        return out
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture(perform: onClose)
            // On a small screen there is no room for an invitation, and a phone lying on its side has to scroll.
            ViewThatFits(in: .vertical) {
                card(inviting: true)
                card(inviting: false)
                ScrollView { card(inviting: false) }.scrollIndicators(.hidden)
            }
        }
        .onAppear {
            pressed = true
            if book.format.isReflowable { invitation = ClassicsRoom.shared.invitation(after: book, owned: owned) }
        }
        .task { if next == nil { part = await ClassicsRoom.shared.part(after: book) } }
        .accessibilityAddTraits(.isModal)
    }

    private func card(inviting: Bool) -> some View {
        VStack(spacing: 18) {
            FinishedSeal(size: 96)
                .scaleEffect(pressed || reduceMotion ? 1 : 2.1)
                .opacity(pressed ? 1 : 0)
                .animation(.spring(response: 0.32, dampingFraction: 0.58), value: pressed)
            VStack(spacing: 5) {
                Text(L10n.t("読み終えました", "You finished it")).font(DuoFont.caption(13)).foregroundStyle(desk.accent)
                Text(book.title).font(DuoFont.title(20)).foregroundStyle(desk.ink).multilineTextAlignment(.center).lineLimit(3)
            }
            HStack(spacing: 26) {
                ForEach(facts, id: \.1) { f in
                    VStack(spacing: 2) {
                        Text(f.0).font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(desk.ink)
                        Text(f.1).font(DuoFont.caption(11)).foregroundStyle(desk.ink.opacity(0.76))
                    }
                }
            }
            if let next {
                nextVolume(next)
            } else if let part {
                let name = SeriesName.parse(part.name)?.part ?? part.name
                ReadButton(work: part, desk: desk, title: L10n.t("つづきの「\(name)」を読む", "Go on with “\(name)”"), height: 50) { onFetch(part) }
            } else if inviting, let o = invitation {
                OpeningCard(opening: o, size: CGSize(width: 318, height: 196), desk: desk, heading: L10n.t("つぎの一冊", "What to read next"), onRead: { onFetch(o.work) })
            }
            HStack(spacing: 10) {
                button(L10n.t("余韻にひたる", "Stay here"), filled: false, onClose)
                button(L10n.t("本棚へ", "To the shelf"), filled: next == nil && part == nil, onShelf)
            }
        }
        .padding(24)
        .frame(maxWidth: 380)
        .deskGlass(desk, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .padding(16)
    }

    private func nextVolume(_ next: Book) -> some View {
        Button { onNext(next) } label: {
            HStack(spacing: 14) {
                CoverImage(book: next, version: coverVersion)
                    .frame(width: 46, height: 65)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("つづけて読む", "Read on")).font(DuoFont.caption(12)).opacity(0.8)
                    Text(next.title).font(DuoFont.title(15)).lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.right").font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(desk.onAccent)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(desk.accent))
        }
        .buttonStyle(PressableStyle(scale: 0.97))
    }

    private func button(_ title: String, filled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(filled ? desk.onAccent : desk.ink)
                .frame(maxWidth: .infinity).frame(height: 46)
                .background(Capsule().fill(filled ? desk.accent : desk.ink.opacity(0.10)))
        }
        .buttonStyle(PressableStyle(scale: 0.96))
    }
}
