import Foundation

enum L10n {
    static let isJa: Bool = Locale.preferredLanguages.first?.hasPrefix("ja") ?? false
    static func t(_ ja: String, _ en: String) -> String { isJa ? ja : en }
    /// Dates follow the language of the words around them.
    static let locale = isJa ? Locale(identifier: "ja_JP") : Locale.current

    static var appName: String { "Viewer DUO" }
    static var librarySubtitle: String { t("紙のように、めくる。", "Turn pages like paper.") }
    static var addBooks: String { t("本を追加", "Add books") }
    static var emptyTitle: String { t("まだ本がありません", "No books yet") }
    static var emptyBody: String { t("「本を追加」からファイルを取り込んでください。\nPDF / EPUB / TXT / ZIP / RAR / 画像フォルダ", "Tap Add books to import files.\nPDF / EPUB / TXT / ZIP / RAR / image folders") }
    static var importing: String { t("取り込み中…", "Importing…") }
    static var imageBook: String { t("画像", "Images") }
    static var turnStyle: String { t("めくり方", "Page turn") }
    static var turnCurl: String { t("紙をめくる", "Paper curl") }
    static var turnSlide: String { t("2枚ずつスライド", "Slide two at a time") }
    static var delete: String { t("削除", "Delete") }
    static var deleteConfirm: String { t("この本を削除しますか？", "Delete this book?") }
    static var deleteMessage: String { t("ライブラリから取り除きます。元のファイルには影響しません。", "It will be removed from the library. The original file is untouched.") }
    static var rename: String { t("名前を変更", "Rename") }
    static var renameTitle: String { t("タイトル", "Title") }
    static var author: String { t("著者", "Author") }
    static var cancel: String { t("キャンセル", "Cancel") }
    static var ok: String { t("OK", "OK") }
    static var done: String { t("完了", "Done") }
    static var settings: String { t("設定", "Settings") }
    static var about: String { t("このアプリについて", "About") }
    static var appearance: String { t("見た目", "Appearance") }
    static var desk: String { t("机", "Desk") }
    static var paper: String { t("紙", "Paper") }
    static var typography: String { t("文字", "Typography") }
    static var font: String { t("書体", "Typeface") }
    static var fontSize: String { t("文字の大きさ", "Text size") }
    static var lineSpacing: String { t("行間", "Line spacing") }
    static var margins: String { t("余白", "Margins") }
    static var reading: String { t("読書", "Reading") }
    static var layout: String { t("レイアウト", "Layout") }
    static var layoutAuto: String { t("自動", "Auto") }
    static var layoutSingle: String { t("単ページ", "Single") }
    static var layoutSpread: String { t("見開き", "Spread") }
    static var rtl: String { t("右開き（縦書き・漫画）", "Right-to-left (vertical text / manga)") }
    static var vertical: String { t("縦書き", "Vertical writing") }
    static var followGlobal: String { t("全体設定に従う", "Follow global setting") }
    static var on: String { t("オン", "On") }
    static var off: String { t("オフ", "Off") }
    static var thisBook: String { t("この本", "This book") }
    static var warmth: String { t("暖色フィルター", "Warm filter") }
    static var haptics: String { t("ページをめくる手応え", "Page-turn haptics") }
    static var keepAwake: String { t("読書中はスリープしない", "Keep screen awake while reading") }
    static var coverAlone: String { t("最初のページを単独で表示", "Show the first page alone") }
    static var pageStack: String { t("ページの厚みを表示", "Show page thickness") }
    static var curlSoftness: String { t("めくりの柔らかさ", "Curl softness") }
    static var back: String { t("ライブラリへ戻る", "Back to library") }
    static var chapters: String { t("目次", "Contents") }
    static var bookmarks: String { t("しおり", "Bookmarks") }
    static var addBookmark: String { t("しおりを挟む", "Add bookmark") }
    static var removeBookmark: String { t("しおりを外す", "Remove bookmark") }
    static var noBookmarks: String { t("しおりはまだありません", "No bookmarks yet") }
    static var noChapters: String { t("目次がありません", "No table of contents") }
    static var search: String { t("検索", "Search") }
    static var searchPlaceholder: String { t("本文を検索", "Search in this book") }
    static var noResults: String { t("見つかりませんでした", "No matches") }
    static var searchUnavailable: String { t("この形式では本文検索を使えません", "Text search is not available for this format") }
    static var page: String { t("ページ", "Page") }
    static var importFailed: String { t("取り込めませんでした", "Import failed") }
    static var importFailedBody: String { t("対応していない形式か、壊れたファイルです。iCloudのファイルは通信できる状態でもう一度お試しください。", "The file is unsupported or damaged. For iCloud files, try again while online.") }
    static var openFailed: String { t("この本を開けません", "This book cannot be opened") }
    static var loading: String { t("読み込み中…", "Loading…") }
    static var chapterN: String { t("第%d章", "Chapter %d") }
    static var sort: String { t("並べ替え", "Sort") }
    static var sortRecent: String { t("最近開いた順", "Recently opened") }
    static var sortTitle: String { t("タイトル順", "Title") }
    static var sortAuthor: String { t("著者順", "Author") }
    static var sortAdded: String { t("追加した順", "Date added") }
    static var version: String { t("バージョン", "Version") }
    static var continueReading: String { t("続きから読む", "Continue reading") }
    static var zoomHint: String { t("ピンチで拡大、タップで閉じる", "Pinch to zoom, tap to close") }
    static var duoTitle: String { "iPhone Duo" }
    static var duoBody: String { t("iPhone Duoを開くと、ヒンジを本の背にした見開き表示になります。", "On iPhone Duo the hinge becomes the spine of an open book.") }
    static var supportedFormats: String { t("対応形式", "Formats") }
    static var privacyNote: String { t("本はすべて端末内に保存され、外部へ送信されません。名作文庫で選んだ作品だけを、配布元のサイトから受け取ります。", "Every book stays on your device. Nothing is uploaded. Only the works you choose in Classics are downloaded, from the libraries that offer them.") }
    static var sample: String { t("サンプル", "Sample") }
    static var autoTurn: String { t("自動でめくる", "Turn pages automatically") }
    static var startAuto: String { t("自動めくりを始める", "Start turning pages") }
    static var paceHint: String { t("1ページにかける時間。＋と－で好きな長さに。", "The time each page stays. Set any length with + and −.") }
    static var handOrNot: String { t("オンでは手があらわれてめくります。オフにすると、手は出ずにページだけがめくれます。", "On, a hand comes and turns each page. Off, the pages turn without it.") }
    static var paceShorter: String { t("短くする", "Shorter") }
    static var paceLonger: String { t("長くする", "Longer") }
    static var stopAuto: String { t("自動読書を止める", "Stop hands-free reading") }
    static var speechRate: String { t("読み上げの速さ", "Reading speed") }
    static var nothingToRead: String { t("読み上げられる文字がありません", "There is no text to read aloud") }
    static var nextPage: String { t("次のページ", "Next page") }
    static var previousPage: String { t("前のページ", "Previous page") }
    static var bookPage: String { t("本のページ", "Book page") }
    static var pageTurnA11yHint: String { t("上下にスワイプでページをめくる。ダブルタップで操作パネル。", "Swipe up or down to turn pages. Double-tap for controls.") }
    static var aboutBody: String {
        t("""
        Viewer DUOは、紙の本をめくる感触をそのまま画面に持ち込んだ書籍ビューアです。

        ページは1枚ずつ物理的な紙として計算され、指の動きに合わせて曲がり、影を落とし、手を離すと自然に落ち着きます。

        名作文庫では、一万六千を超える青空文庫の作品を、書き出しの言葉や読む時間から選んで本棚に置けます。

        気に入った一節に線を引き、声で読んでもらい、雨の音を聴きながら読む。読んだ日には、本棚の暦に表紙が並びます。

        対応形式：PDF、EPUB（漫画の固定レイアウトも可）、TXT（青空文庫のふりがな・傍点も）、ZIP/CBZ、RAR/CBR、画像フォルダ。

        本はすべて端末内に保存され、外部へ送信されることはありません。
        """, """
        Viewer DUO brings the feel of turning real paper to the screen.

        Each page is worked out as a physical sheet: it bends with your finger, casts a shadow, and settles naturally when you let go.

        Classics brings great books out of copyright to your shelf, chosen by their first words or by the time you have.

        Mark a passage you like, have the book read to you, read to the sound of rain. On the days you read, covers fill the calendar.

        Formats: PDF, EPUB (including fixed-layout comics), TXT, ZIP/CBZ, RAR/CBR and image folders.

        Every book stays on your device. Nothing is uploaded.
        """)
    }

    /// "約12分" / "12 min", "3時間20分" / "3 h 20 min".
    static func duration(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        guard minutes >= 1 else { return t("1分未満", "under a minute") }
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return t("約\(m)分", "\(m) min") }
        return m == 0 ? t("約\(h)時間", "\(h) h") : t("\(h)時間\(m)分", "\(h) h \(m) min")
    }

    /// "木" / "T".
    static func weekday(_ date: Date) -> String { date.formatted(.dateTime.weekday(.narrow).locale(locale)) }
    /// "12月24日(木)" / "Thu, Dec 24".
    static func dayName(_ date: Date) -> String { date.formatted(.dateTime.month().day().weekday(.abbreviated).locale(locale)) }
    /// "2026年12月" / "December 2026".
    static func monthName(_ date: Date) -> String { date.formatted(.dateTime.year().month(.wide).locale(locale)) }
}
