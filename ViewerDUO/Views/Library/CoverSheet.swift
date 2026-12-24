import PhotosUI
import SwiftUI

/// Another cover for a book: the one it came with, a picture from the photo library, or one of our bindings in the
/// traditional colours. The book stands on a shelf while it is being dressed.
struct CoverSheet: View {
    private enum Choice { case own, picture, bound }

    @EnvironmentObject private var library: Library
    @EnvironmentObject private var settings: DuoSettings
    @Environment(\.dismiss) private var dismiss
    let book: Book
    @State private var choice: Choice
    @State private var style: CoverArt.Style
    @State private var colour: Int
    /// The cover the book came with.
    @State private var own: UIImage?
    /// The reader's picture, and whether it has only just been chosen.
    @State private var picture: UIImage?
    @State private var isNew = false
    /// The binding at full size.
    @State private var bound: UIImage?
    @State private var picking = false
    @State private var picked: PhotosPickerItem?
    @State private var loading = false
    @State private var failed = false

    init(book: Book) {
        self.book = book
        let art = CoverArt(book), worn = CoverStore.shared.cached(book.id)
        _style = State(initialValue: art.style)
        _colour = State(initialValue: art.colour)
        switch book.dress {
        case nil:
            _choice = State(initialValue: .own)
            _own = State(initialValue: worn)
        case .picture:
            _choice = State(initialValue: .picture)
            _picture = State(initialValue: worn)
        case .bound:
            _choice = State(initialValue: .bound)
            _bound = State(initialValue: worn)
        }
    }

    /// The book as it would look.
    private var dressed: Book {
        var b = book
        switch choice {
        case .own: b.dress = nil
        case .picture: b.dress = .picture("")
        case .bound: b.dress = .bound(style: style.rawValue, dye: colour)
        }
        return b
    }

    private var image: UIImage? {
        switch choice {
        case .own: return own
        case .picture: return picture
        case .bound: return bound
        }
    }

    private var ownName: String { book.format == .txt ? L10n.t("おまかせ", "Automatic") : L10n.t("もとの表紙", "Original") }

    private var caption: String {
        switch choice {
        case .own: return ownName
        case .picture: return L10n.t("写真", "Photo")
        case .bound: return L10n.t("\(style.name)・\(CoverArt.dyeNames[colour])", "\(style.name) · \(CoverArt.dyeNames[colour])")
        }
    }

    var body: some View {
        let desk = settings.desk
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    stand(desk)
                    VStack(spacing: 18) {
                        Text(caption).font(DuoFont.title(16)).foregroundStyle(desk.ink)
                        dyes(desk)
                        covers(desk)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 34)
                    .frame(maxWidth: 580)
                }
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background { DeskBackground(desk: desk) }
            .navigationTitle(L10n.t("表紙を替える", "Change cover"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L10n.done) { wear() }.disabled(loading) }
            }
        }
        .tint(desk.accent)
        .preferredColorScheme(desk.isDark ? .dark : .light)
        .photosPicker(isPresented: $picking, selection: $picked, matching: .images)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task { await take(item) }
        }
        .alert(L10n.t("写真を読み込めませんでした", "The photo could not be loaded"), isPresented: $failed) { Button(L10n.ok, role: .cancel) {} }
        .task { await lookUp() }
        .task(id: Dress.bound(style: style.rawValue, dye: colour).rawValue) {
            let book = book, dress = Dress.bound(style: style.rawValue, dye: colour)
            let drawn = await Task.detached(priority: .userInitiated) { CoverArt(title: book.title, author: book.author, dress: dress).image() }.value
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.22)) { bound = drawn }
        }
        .onAppear {
            guard ScreenshotMode.target == "cover" else { return }
            choice = .bound
            style = .rings
            colour = 4
        }
    }

    // MARK: - Parts

    /// The book on its shelf, in a light of its own colour.
    private func stand(_ desk: DeskStyle) -> some View {
        let rtl = book.opensRight(settings), size = coverSize(image, in: CGSize(width: 230, height: 232)), b = dressed
        return VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                Color.clear
                BookFace(book: b, image: image, rtl: rtl, size: size)
                    .id(image.map { ObjectIdentifier($0) })
                    .transition(.opacity)
                    .shadow(color: .black.opacity(0.5), radius: 10, x: rtl ? -5 : 5, y: 4)
                if loading { ProgressView().controlSize(.large).tint(.white).frame(maxHeight: .infinity) }
            }
            .frame(height: 262)
            .background {
                RadialGradient(colors: [Color(CoverArt(b).dye.light).opacity(desk.isDark ? 0.42 : 0.5), .clear], center: .center, startRadius: 20, endRadius: 300)
                    .frame(height: 560)
                    .allowsHitTesting(false)
            }
            .zIndex(1)
            ShelfBoard(desk: desk).padding(.top, -5)
        }
        .accessibilityHidden(true)
    }

    private func dyes(_ desk: DeskStyle) -> some View {
        HStack(spacing: 0) {
            ForEach(CoverArt.dyes.indices, id: \.self) { i in
                let dye = CoverArt.dyes[i], on = choice == .bound && colour == i
                Button { choose(.bound) { colour = i } } label: {
                    Circle()
                        .fill(LinearGradient(colors: [Color(dye.light), Color(dye.base), Color(dye.deep)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 26, height: 26)
                        .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.7))
                        .overlay(Circle().stroke(desk.accent, lineWidth: on ? 2.5 : 0).padding(-4))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(CoverArt.dyeNames[i])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(maxWidth: 460)
    }

    private func covers(_ desk: DeskStyle) -> some View {
        let rtl = book.opensRight(settings), room = CGSize(width: 68, height: 97)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 76, maximum: 100), spacing: 10)], spacing: 18) {
            tile(ownName, on: choice == .own, desk) {
                if let own { BookFace(book: plain, image: own, rtl: rtl, size: coverSize(own, in: room)) } else { ProgressView() }
            } action: { choose(.own) {} }
            tile(L10n.t("写真", "Photo"), on: choice == .picture, desk) {
                if let picture {
                    BookFace(book: plain, image: picture, rtl: rtl, size: coverSize(picture, in: room))
                } else {
                    Image(systemName: "photo.badge.plus").font(.system(size: 22)).foregroundStyle(desk.accent)
                        .frame(width: room.width, height: room.height)
                        .background(RoundedRectangle(cornerRadius: 4).fill(desk.ink.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(desk.ink.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                }
            } action: {
                // The picture at hand comes back at once; a second tap looks for another one.
                if picture != nil, choice != .picture { choose(.picture) {} } else { settings.tap(); picking = true }
            }
            ForEach(CoverArt.Style.allCases) { s in
                tile(s.name, on: choice == .bound && style == s, desk) {
                    Sample(book: book, dress: .bound(style: s.rawValue, dye: colour), rtl: rtl, room: room)
                } action: { choose(.bound) { style = s } }
            }
        }
    }

    private func tile<Face: View>(_ name: String, on: Bool, _ desk: DeskStyle, @ViewBuilder face: () -> Face, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                face()
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(desk.accent, lineWidth: on ? 2.5 : 0).padding(-4.5))
                    .shadow(color: .black.opacity(0.38), radius: 4, x: 0, y: 2)
                    .frame(height: 97, alignment: .bottom)
                Text(name).font(DuoFont.caption(11.5)).foregroundStyle(on ? desk.accent : desk.ink.opacity(0.82)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    /// The book in the cover it came with.
    private var plain: Book {
        var b = book
        b.dress = nil
        return b
    }

    // MARK: - Choosing

    private func choose(_ next: Choice, _ change: () -> Void) {
        settings.tap()
        withAnimation(.easeInOut(duration: 0.22)) {
            choice = next
            change()
        }
    }

    /// Reads the cover of the book itself, and the worn one if the shelf had not loaded it yet.
    private func lookUp() async {
        if book.dress != nil, image == nil {
            let worn = await CoverStore.shared.load(book.id)
            if case .picture? = book.dress { picture = picture ?? worn } else { bound = bound ?? worn }
        }
        guard own == nil else { return }
        let plain = plain, file = library.fileURL(for: book)
        let found = await Task.detached(priority: .userInitiated) {
            CoverStore.own(plain, fileURL: file) ?? CoverArt(plain).image()
        }.value
        withAnimation(.easeInOut(duration: 0.22)) { own = found }
    }

    private func take(_ item: PhotosPickerItem) async {
        loading = true
        defer { loading = false }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let cut = await Task.detached(priority: .userInitiated, operation: { ImageLoader.downsampled(data, maxPixel: 1600).map(CoverStore.cut) }).value else {
            failed = true
            return
        }
        isNew = true
        withAnimation(.easeInOut(duration: 0.22)) {
            picture = cut
            choice = .picture
        }
    }

    private func wear() {
        switch choice {
        case .own: if book.dress != nil { library.dress(book, nil, picture: own) }
        case .picture: if let picture, isNew { library.dress(book, .picture(String(UUID().uuidString.prefix(8))), picture: picture) }
        case .bound:
            // Drawn again: what is on the screen may still be the binding tapped before.
            let dress = Dress.bound(style: style.rawValue, dye: colour)
            if dress != book.dress { library.dress(book, dress, picture: CoverArt(title: book.title, author: book.author, dress: dress).image()) }
        }
        dismiss()
    }
}

/// A small book in one of the bindings, drawn away from the main thread.
private struct Sample: View {
    let book: Book
    let dress: Dress
    let rtl: Bool
    let room: CGSize
    @State private var image: UIImage?

    private var dressed: Book {
        var b = book
        b.dress = dress
        return b
    }

    var body: some View {
        let b = dressed
        BookFace(book: b, image: image, rtl: rtl, size: room)
            .task(id: dress.rawValue) {
                let drawn = await Task.detached(priority: .userInitiated) { CoverArt(b).image(scale: 1) }.value
                if !Task.isCancelled { image = drawn }
            }
    }
}
