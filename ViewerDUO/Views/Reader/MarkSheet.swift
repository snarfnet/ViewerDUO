import SwiftUI

/// One marked passage: its colour, a note, and what else can be done with it.
struct MarkSheet: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var settings: DuoSettings
    @Environment(\.dismiss) private var dismiss
    let book: Book
    let id: UUID
    /// The note was asked for, so the keyboard comes up at once.
    var writing = false
    let onCard: (String) -> Void
    @State private var note = ""
    @FocusState private var focused: Bool

    private var mark: Highlight? { library.book(withID: book.id)?.highlights?.first { $0.id == id } }

    var body: some View {
        let desk = settings.desk
        ScrollView {
            if let mark {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 12) {
                        RoundedRectangle(cornerRadius: 2).fill(mark.ink.color).frame(width: 4)
                        Text(mark.quote).font(DuoFont.passage(16)).lineSpacing(5).lineLimit(6).textSelection(.enabled)
                        Spacer(minLength: 0)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        ForEach(Highlight.Ink.allCases, id: \.self) { ink in
                            InkDot(ink: ink, selected: ink == mark.ink, size: 30) {
                                settings.tap()
                                settings.lastInk = ink
                                library.changeHighlight(book, id: id) { $0.ink = ink }
                            }
                        }
                        Spacer()
                    }
                    TextField(L10n.t("メモを書く", "Write a note"), text: $note, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($focused)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.06)))
                        .onChange(of: note) { _, v in
                            let text = String(v.prefix(4000))
                            if text != v { note = text }
                            library.changeHighlight(book, id: id) { $0.note = text.isEmpty ? nil : text }
                        }
                    HStack(spacing: 10) {
                        action("doc.on.doc", L10n.t("コピー", "Copy")) {
                            UIPasteboard.general.string = mark.quote
                            dismiss()
                        }
                        action("photo.artframe", L10n.t("カード", "Card")) { onCard(mark.quote) }
                        action("trash", L10n.delete, role: .destructive) {
                            library.removeHighlight(book, id: id)
                            dismiss()
                        }
                    }
                }
                .padding(20)
                .padding(.top, 6)
            }
        }
        .tint(desk.accent)
        .preferredColorScheme(desk.isDark ? .dark : .light)
        .presentationDetents([.height(380), .large])
        .presentationDragIndicator(.visible)
        .deskPanel(desk)
        .onAppear {
            note = mark?.note ?? ""
            if writing { focused = true }
        }
    }

    private func action(_ symbol: String, _ title: String, role: ButtonRole? = nil, _ run: @escaping () -> Void) -> some View {
        Button(role: role) {
            settings.tap()
            run()
        } label: {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(height: 22)
                Text(title).font(DuoFont.caption(12))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.06)))
        }
        .buttonStyle(PressableStyle(scale: 0.96))
        .foregroundStyle(role == .destructive ? Color.red : Color.primary)
    }
}
