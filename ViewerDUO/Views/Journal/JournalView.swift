import SwiftUI

/// What was read when: the goal, the week, a month of covers, and every passage worth keeping.
struct JournalView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var settings: DuoSettings
    @Environment(\.dismiss) private var dismiss
    /// Opens a book, at a marked passage if one is given.
    let onOpen: (Book, Highlight?) -> Void
    @State private var month = Date()
    @State private var picked: Date?
    @State private var card: Passage?

    /// A marked passage together with its book.
    struct Passage: Identifiable, Hashable {
        let mark: Highlight
        let book: Book
        var id: UUID { mark.id }
    }

    private var passages: [Passage] {
        library.books.flatMap { b in (b.highlights ?? []).map { Passage(mark: $0, book: b) } }.sorted { $0.mark.createdAt > $1.mark.createdAt }
    }

    var body: some View {
        let desk = settings.desk
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    today(desk)
                    calendar(desk)
                    totals(desk)
                    marks(desk)
                    finished(desk)
                }
                .padding(16)
                .padding(.bottom, 20)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background { DeskBackground(desk: desk) }
            .navigationTitle(L10n.t("読書の記録", "Reading journal"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.done) { dismiss() } } }
        }
        .tint(desk.accent)
        .preferredColorScheme(desk.isDark ? .dark : .light)
        .sheet(item: $card) { p in
            QuoteCardSheet(text: p.mark.quote, title: p.book.title, author: p.book.author, vertical: L10n.isJa && p.book.format.isReflowable)
                .environmentObject(settings)
        }
    }

    private func panel<C: View>(_ desk: DeskStyle, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14, content: content)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                // Not glass: this much of it on one screen would blur a whole page behind numbers.
                RoundedRectangle(cornerRadius: 26, style: .continuous).fill(desk.shadow.opacity(desk.isDark ? 0.62 : 0))
                    .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.white.opacity(desk.isDark ? 0 : 0.62)))
            }
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(desk.ink.opacity(0.13), lineWidth: 0.7))
    }

    private func heading(_ title: String, _ desk: DeskStyle) -> some View {
        Text(title).font(DuoFont.title(16)).foregroundStyle(desk.ink).accessibilityAddTraits(.isHeader)
    }

    // MARK: - Today and the week

    private func today(_ desk: DeskStyle) -> some View {
        let seconds = library.log.day(Date()).seconds
        let minutes = Int(seconds / 60), streak = library.log.streak()
        return panel(desk) {
            HStack(spacing: 20) {
                GoalRing(seconds: seconds, goal: settings.dailyGoal, desk: desk, line: 11) {
                    VStack(spacing: -2) {
                        Text("\(minutes)").font(.system(size: 40, weight: .semibold, design: .rounded)).foregroundStyle(desk.ink).minimumScaleFactor(0.5).lineLimit(1)
                        Text(L10n.t("分", "min")).font(DuoFont.caption(12)).foregroundStyle(desk.ink.opacity(0.76))
                    }
                    .padding(.horizontal, 14)
                }
                .frame(width: 124, height: 124)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L10n.t("今日は\(minutes)分読みました", "\(minutes) minutes read today"))
                VStack(alignment: .leading, spacing: 9) {
                    Text(cheer(minutes)).font(DuoFont.title(17)).foregroundStyle(desk.ink).fixedSize(horizontal: false, vertical: true)
                    if streak > 0 { StreakLabel(days: streak, desk: desk) }
                    HStack(spacing: 8) {
                        goalButton(-5, "minus", desk)
                        Text(L10n.t("目標 \(settings.dailyGoal)分", "Goal \(settings.dailyGoal) min")).font(DuoFont.caption(13)).monospacedDigit().foregroundStyle(desk.ink.opacity(0.86))
                        goalButton(5, "plus", desk)
                    }
                }
                Spacer(minLength: 0)
            }
            WeekBars(days: library.log.lastDays(7), goal: settings.dailyGoal, desk: desk).frame(height: 128)
        }
    }

    private func cheer(_ minutes: Int) -> String {
        let goal = settings.dailyGoal
        if minutes >= goal { return L10n.t("今日の目標を達成しました", "Today's goal is reached") }
        if minutes == 0 { return L10n.t("今日はまだ開いていません", "No reading yet today") }
        return L10n.t("目標まであと\(goal - minutes)分", "\(goal - minutes) min to go")
    }

    private func goalButton(_ step: Int, _ symbol: String, _ desk: DeskStyle) -> some View {
        GlyphButton(desk: desk, systemName: symbol, label: step > 0 ? L10n.t("目標を増やす", "Raise goal") : L10n.t("目標を減らす", "Lower goal"), size: 30) {
            settings.tap()
            settings.dailyGoal = min(240, max(5, settings.dailyGoal + step))
        }
        .buttonRepeatBehavior(.enabled)
    }

    // MARK: - A month of covers

    private func calendar(_ desk: DeskStyle) -> some View {
        let grid = ReadingLog.monthGrid(containing: month)
        let cal = Calendar.current
        let now = cal.isDate(month, equalTo: Date(), toGranularity: .month)
        return panel(desk) {
            HStack {
                heading(L10n.monthName(month), desk)
                Spacer()
                GlyphButton(desk: desk, systemName: "chevron.left", label: L10n.t("前の月", "Previous month"), size: 32) { turnMonth(-1) }
                GlyphButton(desk: desk, systemName: "chevron.right", label: L10n.t("次の月", "Next month"), size: 32) { turnMonth(1) }
                    .disabled(now)
            }
            Grid(horizontalSpacing: 5, verticalSpacing: 7) {
                GridRow {
                    ForEach(0..<7, id: \.self) { i in
                        Text(weekdays[i]).font(DuoFont.caption(10)).foregroundStyle(desk.ink.opacity(0.72)).frame(maxWidth: .infinity)
                    }
                }
                ForEach(grid.indices, id: \.self) { w in
                    GridRow {
                        ForEach(0..<7, id: \.self) { i in
                            if let day = grid[w][i] { dayCell(day, desk) } else { Color.clear.frame(height: 1) }
                        }
                    }
                }
            }
            if let picked { dayDetail(picked, desk) }
        }
    }

    private var weekdays: [String] {
        var cal = Calendar.current
        cal.locale = L10n.locale
        let names = cal.veryShortStandaloneWeekdaySymbols, first = cal.firstWeekday - 1
        return (0..<7).map { names[(first + $0) % 7] }
    }

    private func turnMonth(_ step: Int) {
        settings.tap()
        picked = nil
        month = Calendar.current.date(byAdding: .month, value: step, to: month) ?? month
    }

    private func dayCell(_ day: Date, _ desk: DeskStyle) -> some View {
        let today = Calendar.current.isDateInToday(day), future = day > Date()
        let entry = library.log.day(day)
        let book = library.log.mainBook(on: day).flatMap { library.book(withID: $0) }
        return Button {
            settings.tap()
            withAnimation(.easeOut(duration: 0.18)) { picked = picked == day ? nil : day }
        } label: {
            VStack(spacing: 3) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(desk.ink.opacity(future ? 0.03 : 0.08))
                    if let book {
                        CoverImage(book: book, version: library.coverVersion)
                            .overlay { BookLight(rtl: book.opensRight(settings)) }
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    } else if entry.seconds >= ReadingLog.countsFrom {
                        // Read, but the book has left the shelf since.
                        Image(systemName: "book.closed").font(.system(size: 13)).foregroundStyle(desk.ink.opacity(0.5))
                    }
                }
                .aspectRatio(0.71, contentMode: .fit)
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(picked == day ? desk.accent : .clear, lineWidth: 2))
                Text("\(Calendar.current.component(.day, from: day))")
                    .font(.system(size: 10, weight: today ? .bold : .medium, design: .rounded)).monospacedDigit()
                    .foregroundStyle(today ? desk.onAccent : desk.ink.opacity(future ? 0.32 : 0.74))
                    .frame(minWidth: 17, minHeight: 15)
                    .background { if today { Capsule().fill(desk.accent) } }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.94))
        .disabled(future)
        .accessibilityLabel(L10n.dayName(day))
        .accessibilityValue(entry.seconds >= 60 ? "\(L10n.duration(entry.seconds)) \(book?.title ?? "")" : L10n.t("記録なし", "No reading"))
    }

    private func dayDetail(_ day: Date, _ desk: DeskStyle) -> some View {
        let entry = library.log.day(day)
        let read = entry.books.compactMap { id, s -> (Book, Double)? in
            UUID(uuidString: id).flatMap { library.book(withID: $0) }.map { ($0, s) }
        }.sorted { $0.1 > $1.1 }.prefix(4)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.dayName(day)).font(DuoFont.title(14)).foregroundStyle(desk.ink)
                Spacer()
                Text(entry.seconds >= 60 ? L10n.duration(entry.seconds) : L10n.t("記録なし", "No reading")).font(DuoFont.caption(13)).foregroundStyle(desk.ink.opacity(0.8))
            }
            ForEach(Array(read), id: \.0.id) { book, seconds in
                Button { onOpen(book, nil) } label: {
                    HStack(spacing: 10) {
                        CoverImage(book: book, version: library.coverVersion).frame(width: 22, height: 31).clipShape(RoundedRectangle(cornerRadius: 2))
                        Text(book.title).font(DuoFont.body(13)).lineLimit(1)
                        Spacer()
                        Text(L10n.duration(seconds)).font(DuoFont.caption(12)).foregroundStyle(desk.ink.opacity(0.7))
                    }
                    .foregroundStyle(desk.ink)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.98))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(desk.ink.opacity(0.07)))
        .transition(.opacity)
    }

    // MARK: - Totals

    private func totals(_ desk: DeskStyle) -> some View {
        let done = library.books.filter { $0.shelf == .finished }.count
        let pages = library.log.days.values.reduce(0) { $0 + $1.pages }
        let tiles: [(String, String, String)] = [
            ("clock", L10n.duration(max(library.log.totalSeconds, library.books.reduce(0) { $0 + $1.readingSeconds })), L10n.t("読んだ時間", "Time read")),
            ("checkmark.seal", L10n.t("\(done)冊", "\(done)"), L10n.t("読み終えた本", "Books finished")),
            ("doc.on.doc", "\(pages)", L10n.t("めくったページ", "Pages turned")),
            ("highlighter", "\(passages.count)", L10n.t("マーカー", "Marks")),
        ]
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            ForEach(tiles, id: \.0) { t in
                panel(desk) {
                    HStack(spacing: 12) {
                        Image(systemName: t.0).font(.system(size: 18, weight: .medium)).foregroundStyle(desk.accent).frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(t.1).font(.system(size: 19, weight: .semibold, design: .rounded)).foregroundStyle(desk.ink).lineLimit(1).minimumScaleFactor(0.6)
                            Text(t.2).font(DuoFont.caption(11)).foregroundStyle(desk.ink.opacity(0.76)).lineLimit(1)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: - Marked passages

    /// One of the marked passages, another one each day.
    private var ofTheDay: Passage? {
        let short = passages.filter { (8...140).contains($0.mark.quote.count) }
        guard !short.isEmpty else { return nil }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        return short.sorted { $0.id.uuidString < $1.id.uuidString }[day % short.count]
    }

    @ViewBuilder
    private func marks(_ desk: DeskStyle) -> some View {
        if let p = ofTheDay {
            panel(desk) {
                HStack {
                    heading(L10n.t("今日の一節", "A passage for today"), desk)
                    Spacer()
                    GlyphButton(desk: desk, systemName: "photo.artframe", label: L10n.t("カードにする", "Make a card"), size: 34) { card = p }
                }
                Button { onOpen(p.book, p.mark) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        RoundedRectangle(cornerRadius: 2).fill(p.mark.ink.color).frame(width: 4)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(p.mark.quote).font(DuoFont.passage(16)).lineSpacing(6).foregroundStyle(desk.ink).multilineTextAlignment(.leading)
                            Text("— \(p.book.title)").font(DuoFont.caption(12)).foregroundStyle(desk.ink.opacity(0.76)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.98))
                NavigationLink {
                    MarksCollection(passages: passages, onOpen: onOpen)
                } label: {
                    HStack {
                        Text(L10n.t("すべてのマーカー（\(passages.count)）", "All marks (\(passages.count))"))
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                    }
                    .font(DuoFont.caption(14)).foregroundStyle(desk.ink.opacity(0.86))
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
            }
        }
    }

    // MARK: - Finished books

    @ViewBuilder
    private func finished(_ desk: DeskStyle) -> some View {
        let done = library.books.filter { $0.shelf == .finished }.sorted { ($0.finishedAt ?? $0.lastOpened ?? .distantPast) > ($1.finishedAt ?? $1.lastOpened ?? .distantPast) }
        if !done.isEmpty {
            panel(desk) {
                heading(L10n.t("読み終えた本", "Finished books"), desk)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .bottom, spacing: 14) {
                        ForEach(done) { book in
                            Button { onOpen(book, nil) } label: {
                                VStack(spacing: 6) {
                                    CoverLoader(book: book, version: library.coverVersion) { image in
                                        BookFace(book: book, image: image, rtl: book.opensRight(settings), size: coverSize(image, in: CGSize(width: 72, height: 104)))
                                            .shadow(color: .black.opacity(0.35), radius: 4, x: 2, y: 2)
                                    }
                                    Text(book.finishedAt.map { $0.formatted(.dateTime.month(.abbreviated).day().locale(L10n.locale)) } ?? " ")
                                        .font(DuoFont.caption(10)).foregroundStyle(desk.ink.opacity(0.76))
                                }
                            }
                            .buttonStyle(PressableStyle(scale: 0.96))
                            .accessibilityLabel(book.title)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 4)
                }
                .padding(.horizontal, -18)
            }
        }
    }
}

/// Every marked passage of every book.
struct MarksCollection: View {
    @EnvironmentObject var settings: DuoSettings
    let passages: [JournalView.Passage]
    let onOpen: (Book, Highlight?) -> Void
    @State private var query = ""
    @State private var ink: Highlight.Ink?

    private var shown: [JournalView.Passage] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return passages.filter { p in
            (ink == nil || p.mark.ink == ink)
                && (q.isEmpty || p.mark.quote.localizedCaseInsensitiveContains(q) || (p.mark.note ?? "").localizedCaseInsensitiveContains(q) || p.book.title.localizedCaseInsensitiveContains(q))
        }
    }

    private var text: String {
        var seen = Set<UUID>()
        return passages.compactMap { seen.insert($0.book.id).inserted ? MarksText.make(for: $0.book) : nil }.joined(separator: "\n\n")
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    ForEach(Highlight.Ink.allCases, id: \.self) { i in
                        InkDot(ink: i, selected: ink == i, size: 28) { ink = ink == i ? nil : i }
                    }
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(shown) { p in
                    Button { onOpen(p.book, p.mark) } label: { MarkRow(mark: p.mark, bookTitle: p.book.title) }
                        .contextMenu {
                            Button { UIPasteboard.general.string = p.mark.quote } label: { Label(L10n.t("コピー", "Copy"), systemImage: "doc.on.doc") }
                        }
                }
            }
            .listRowBackground(settings.desk.row)
        }
        .onDesk(settings.desk)
        .searchable(text: $query, prompt: L10n.search)
        .overlay {
            if shown.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .navigationTitle(L10n.t("マーカー", "Marks"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: text) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel(L10n.t("マーカーを書き出す", "Export marks"))
            }
        }
    }
}
