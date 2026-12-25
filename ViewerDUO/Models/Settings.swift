import SwiftUI
import UIKit

enum LayoutMode: String, CaseIterable, Identifiable {
    case auto, single, spread
    var id: String { rawValue }
    var name: String {
        switch self {
        case .auto: return L10n.layoutAuto
        case .single: return L10n.layoutSingle
        case .spread: return L10n.layoutSpread
        }
    }
    var symbol: String {
        switch self {
        case .auto: return "rectangle.on.rectangle.angled"
        case .single: return "doc"
        case .spread: return "book"
        }
    }
}

final class DuoSettings: ObservableObject {
    private let d = UserDefaults.standard

    @Published var deskID: String { didSet { d.set(deskID, forKey: "deskID") } }
    @Published var paperID: String { didSet { d.set(paperID, forKey: "paperID") } }
    @Published var fontID: String { didSet { d.set(fontID, forKey: "fontID") } }
    @Published var fontSize: Double { didSet { d.set(fontSize, forKey: "fontSize") } }
    @Published var lineSpacing: Double { didSet { d.set(lineSpacing, forKey: "lineSpacing") } }
    @Published var margin: Double { didSet { d.set(margin, forKey: "margin") } }
    @Published var layoutMode: LayoutMode { didSet { d.set(layoutMode.rawValue, forKey: "layoutMode") } }
    @Published var rightToLeft: Bool { didSet { d.set(rightToLeft, forKey: "rightToLeft") } }
    @Published var verticalText: Bool { didSet { d.set(verticalText, forKey: "verticalText") } }
    @Published var warmth: Double { didSet { d.set(warmth, forKey: "warmth") } }
    @Published var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }
    @Published var keepAwake: Bool { didSet { d.set(keepAwake, forKey: "keepAwake") } }
    @Published var coverAlone: Bool { didSet { d.set(coverAlone, forKey: "coverAlone") } }
    @Published var pageStack: Bool { didSet { d.set(pageStack, forKey: "pageStack") } }
    @Published var curlSoftness: Double { didSet { d.set(curlSoftness, forKey: "curlSoftness") } }
    /// A hand comes and turns the page when the app turns it: after a tap on the edge, on a timer, while reading aloud.
    @Published var turningHand: Bool { didSet { d.set(turningHand, forKey: "turningHand") } }
    /// "curl" turns paper; "slide" shows two pages side by side and swipes both at once.
    @Published var turnStyle: String { didSet { d.set(turnStyle, forKey: "turnStyle") } }
    @Published var sortOrder: String { didSet { d.set(sortOrder, forKey: "sortOrder") } }
    /// The volumes of a series share one place on the shelf.
    @Published var groupSeries: Bool { didSet { d.set(groupSeries, forKey: "groupSeries") } }
    /// The books turn their backs to the room instead of their covers.
    @Published var spines: Bool { didSet { d.set(spines, forKey: "spines") } }
    /// Read-aloud speed (AVSpeechUtterance rate, 0.5 = normal).
    @Published var speechRate: Double { didSet { d.set(speechRate, forKey: "speechRate") } }
    /// How long a page stays when the book turns its own pages.
    @Published var autoTurnSeconds: Int { didSet { d.set(autoTurnSeconds, forKey: "autoTurnSeconds") } }
    @Published var tapMode: TapMode { didSet { d.set(tapMode.rawValue, forKey: "tapMode") } }
    /// Paper used while the device is in dark mode; empty = always the chosen paper.
    @Published var nightPaper: Bool { didSet { d.set(nightPaper, forKey: "nightPaper") } }
    /// Scans, comics and PDFs take on the colour of the paper instead of staying white.
    @Published var tintsPictures: Bool { didSet { d.set(tintsPictures, forKey: "tintsPictures") } }
    /// Minutes of reading to aim for each day.
    @Published var dailyGoal: Int { didSet { d.set(dailyGoal, forKey: "dailyGoal") } }
    /// What the line under the page shows while the controls are hidden.
    @Published var footer: PageFooter { didSet { d.set(footer.rawValue, forKey: "footer") } }
    @Published var ambientVolume: Double { didSet { d.set(ambientVolume, forKey: "ambientVolume") } }
    /// Darkens the page below the lowest brightness of the screen (0...1).
    @Published var dim: Double { didSet { d.set(dim, forKey: "dim") } }
    /// Voice for reading aloud; nil takes the best one installed.
    @Published var voiceID: String? { didSet { d.set(voiceID, forKey: "voiceID") } }
    /// The colour last used to mark words.
    @Published var lastInk: Highlight.Ink { didSet { d.set(lastInk.rawValue, forKey: "lastInk") } }
    /// Dark mode of the device, fed by the root view.
    @Published var systemIsDark = false

    init() {
        deskID = d.string(forKey: "deskID") ?? "walnut"
        paperID = d.string(forKey: "paperID") ?? "cream"
        fontID = d.string(forKey: "fontID") ?? (L10n.isJa ? "mincho" : "serif")
        let fs = d.double(forKey: "fontSize")
        fontSize = fs > 0 ? fs : 17
        let ls = d.double(forKey: "lineSpacing")
        lineSpacing = ls > 0 ? ls : 1.7
        let mg = d.double(forKey: "margin")
        margin = mg > 0 ? mg : 1.0
        layoutMode = LayoutMode(rawValue: d.string(forKey: "layoutMode") ?? "") ?? .auto
        rightToLeft = d.bool(forKey: "rightToLeft")
        verticalText = d.bool(forKey: "verticalText")
        warmth = d.object(forKey: "warmth") == nil ? 0 : d.double(forKey: "warmth")
        haptics = d.object(forKey: "haptics") == nil ? true : d.bool(forKey: "haptics")
        keepAwake = d.object(forKey: "keepAwake") == nil ? true : d.bool(forKey: "keepAwake")
        coverAlone = d.object(forKey: "coverAlone") == nil ? true : d.bool(forKey: "coverAlone")
        pageStack = d.object(forKey: "pageStack") == nil ? true : d.bool(forKey: "pageStack")
        curlSoftness = d.object(forKey: "curlSoftness") == nil ? 0.5 : d.double(forKey: "curlSoftness")
        turningHand = d.object(forKey: "turningHand") == nil ? true : d.bool(forKey: "turningHand")
        sortOrder = d.string(forKey: "sortOrder") ?? "recent"
        groupSeries = d.object(forKey: "groupSeries") == nil ? true : d.bool(forKey: "groupSeries")
        spines = d.bool(forKey: "spines")
        turnStyle = d.string(forKey: "turnStyle") ?? "curl"
        speechRate = d.object(forKey: "speechRate") == nil ? 0.5 : d.double(forKey: "speechRate")
        autoTurnSeconds = d.object(forKey: "autoTurnSeconds") == nil ? AutoPace.standard : AutoPace.clamped(d.integer(forKey: "autoTurnSeconds"))
        tapMode = TapMode(rawValue: d.string(forKey: "tapMode") ?? "") ?? .sides
        nightPaper = d.bool(forKey: "nightPaper")
        tintsPictures = d.object(forKey: "tintsPictures") == nil ? true : d.bool(forKey: "tintsPictures")
        let goal = d.integer(forKey: "dailyGoal")
        dailyGoal = goal > 0 ? goal : 20
        footer = PageFooter(rawValue: d.string(forKey: "footer") ?? "") ?? .page
        ambientVolume = d.object(forKey: "ambientVolume") == nil ? 0.5 : d.double(forKey: "ambientVolume")
        dim = d.double(forKey: "dim")
        voiceID = d.string(forKey: "voiceID")
        lastInk = Highlight.Ink(rawValue: d.string(forKey: "lastInk") ?? "") ?? .lemon
        if ScreenshotMode.isActive {
            deskID = ScreenshotMode.desk ?? "walnut"
            paperID = ScreenshotMode.paper ?? "cream"
            warmth = 0
            dim = 0
            nightPaper = false
            spines = ScreenshotMode.target?.hasPrefix("spines") == true
            footer = .page
            turnStyle = ScreenshotMode.target == "slide" ? "slide" : "curl"
            coverAlone = true
            tintsPictures = true
            turningHand = ScreenshotMode.target?.hasPrefix("hand") == true
        }
    }

    var desk: DeskStyle { DeskStyle.named(deskID) }
    var paper: PaperStyle { nightPaper && systemIsDark ? PaperStyle.named("night") : PaperStyle.named(paperID) }
    var font: FontChoice { FontChoice(rawValue: fontID) ?? .serif }

    /// Snapshot of everything that affects how a text page is rendered.
    var textStyle: TextStyle {
        TextStyle(paper: paper, font: font, fontSize: CGFloat(fontSize), lineSpacing: CGFloat(lineSpacing),
                  margin: CGFloat(margin), vertical: verticalText, tintsPictures: tintsPictures)
    }

    func tap() {
        guard haptics else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    func pageTurned() {
        guard haptics else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.7)
    }

    func thud() {
        guard haptics else { return }
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    }
}

/// The quiet line under the page.
enum PageFooter: String, CaseIterable, Identifiable {
    case page, chapterTime, bookTime, percent, none
    var id: String { rawValue }

    var name: String {
        switch self {
        case .page: return L10n.t("ページ番号", "Page number")
        case .chapterTime: return L10n.t("章の残り時間", "Time left in chapter")
        case .bookTime: return L10n.t("本の残り時間", "Time left in book")
        case .percent: return L10n.t("進みぐあい（％）", "Progress (%)")
        case .none: return L10n.t("表示しない", "Nothing")
        }
    }

    var next: PageFooter {
        let all = Self.allCases
        return all[((all.firstIndex(of: self) ?? 0) + 1) % all.count]
    }
}

/// Everything the text renderer needs to lay out and draw a page.
struct TextStyle: Equatable {
    var paper: PaperStyle
    var font: FontChoice
    var fontSize: CGFloat
    var lineSpacing: CGFloat
    var margin: CGFloat
    var vertical: Bool
    var title: String = ""
    var trimMargins: Bool = false
    /// Scans, comics and PDFs take on the colour of the paper.
    var tintsPictures: Bool = true
    /// The book is bound on the right; decides which half of a divided picture comes first.
    var rightToLeft: Bool = false

    static func == (a: TextStyle, b: TextStyle) -> Bool {
        a.paper.id == b.paper.id && a.font == b.font && a.fontSize == b.fontSize && a.lineSpacing == b.lineSpacing
            && a.margin == b.margin && a.vertical == b.vertical && a.title == b.title && a.trimMargins == b.trimMargins
            && a.tintsPictures == b.tintsPictures && a.rightToLeft == b.rightToLeft
    }
}
