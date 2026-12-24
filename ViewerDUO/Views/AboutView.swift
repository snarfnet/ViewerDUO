import SwiftUI

struct AboutView: View {
    @EnvironmentObject var settings: DuoSettings

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }

    var body: some View {
        let desk = settings.desk
        List {
            Group {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "book.pages")
                            .font(.system(size: 44, weight: .light))
                            .foregroundStyle(desk.accent)
                        Text(L10n.appName).font(.system(size: 24, weight: .bold, design: .serif))
                        Text("\(L10n.version) \(version)").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                Section {
                    Text(L10n.aboutBody).font(.body)
                }
                Section(L10n.duoTitle) {
                    Text(L10n.duoBody)
                }
                Section(L10n.supportedFormats) {
                    Label("PDF", systemImage: "doc.richtext")
                    Label("EPUB", systemImage: "book")
                    Label("TXT", systemImage: "doc.plaintext")
                    Label("ZIP / CBZ", systemImage: "photo.stack")
                    Label("RAR / CBR", systemImage: "photo.stack")
                }
                Section(L10n.t("名作文庫", "Classics")) {
                    Text(L10n.t("日本語の作品は青空文庫、英語の作品は Standard Ebooks のファイルです。作品の一覧は青空文庫が公開している目録（CC BY 2.1 JP）をもとに作りました。どちらの公式アプリでもありません。",
                                "Japanese works come from Aozora Bunko, English ones from Standard Ebooks. The list of works is based on the catalogue published by Aozora Bunko (CC BY 2.1 JP). This app is not affiliated with either."))
                    Link("aozora.gr.jp", destination: URL(string: "https://www.aozora.gr.jp/")!)
                    Link("standardebooks.org", destination: URL(string: "https://standardebooks.org/")!)
                }
                Section(L10n.t("使わせていただいたもの", "Made with")) {
                    ForEach(Licences.all) { LicenceRow(notice: $0) }
                }
                Section {
                    Text(L10n.privacyNote).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .listRowBackground(desk.row)
        }
        .onDesk(desk)
        .navigationTitle(L10n.about)
        .navigationBarTitleDisplayMode(.inline)
    }
}
