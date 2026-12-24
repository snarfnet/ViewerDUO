import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

func near(_ a: CGRect, _ b: CGRect, _ what: String = "", tolerance: CGFloat = 0.01, line: UInt = #line) {
    check(abs(a.minX - b.minX) < tolerance && abs(a.minY - b.minY) < tolerance && abs(a.width - b.width) < tolerance
          && abs(a.height - b.height) < tolerance, "\(what) got \(a), expected \(b)", line: line)
}

func testPageFit() {
    // An A-size page on square paper: full height, centred.
    let f = PageFit(content: CGSize(width: 200, height: 400), paper: CGSize(width: 100, height: 100))
    near(f.full, CGRect(x: 25, y: 0, width: 50, height: 100))
    near(f.place(CGRect(x: 0, y: 200, width: 100, height: 40)), CGRect(x: 25, y: 50, width: 25, height: 10))
    // With the outer 10 % cut off the same words get larger and stay inside the paper.
    let c = PageFit(content: CGSize(width: 100, height: 100), crop: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8), paper: CGSize(width: 80, height: 80))
    near(c.visible, CGRect(x: 0, y: 0, width: 80, height: 80))
    near(c.place(CGRect(x: 10, y: 10, width: 80, height: 80)), CGRect(x: 0, y: 0, width: 80, height: 80))
    near(c.full, CGRect(x: -10, y: -10, width: 100, height: 100))

    // A word at the top left of the page as printed, for every rotation a PDF can ask for.
    let box = CGRect(x: 5, y: 5, width: 100, height: 200)
    near(PageFit.shown(CGRect(x: 15, y: 185, width: 30, height: 10), box: box, rotation: 0), CGRect(x: 10, y: 10, width: 30, height: 10))
    // Turned 90° clockwise the page's left edge is on top and its bottom edge on the left.
    near(PageFit.shown(CGRect(x: 15, y: 15, width: 10, height: 30), box: box, rotation: 90), CGRect(x: 10, y: 10, width: 30, height: 10))
    near(PageFit.shown(CGRect(x: 65, y: 15, width: 30, height: 10), box: box, rotation: 180), CGRect(x: 10, y: 10, width: 30, height: 10))
    near(PageFit.shown(CGRect(x: 85, y: 165, width: 10, height: 30), box: box, rotation: -90), CGRect(x: 10, y: 10, width: 30, height: 10))
}

func testMargins() {
    func page(paper: UInt8, ink: UInt8, _ box: (Int, Int, Int, Int)?, dust: Bool = false) -> [UInt8] {
        var g = Array(repeating: paper, count: 200 * 300)
        if let b = box { for y in b.1..<b.3 { for x in b.0..<b.2 where (x + y) % 3 != 0 { g[y * 200 + x] = ink } } }
        if dust { g[5 * 200 + 3] = ink }
        return g
    }
    near(MarginFinder.content(gray: page(paper: 250, ink: 20, (30, 40, 170, 260)), width: 200, height: 300)!,
         CGRect(x: 0.15, y: 40.0 / 300, width: 0.7, height: 220.0 / 300))
    near(MarginFinder.content(gray: page(paper: 210, ink: 60, (30, 40, 170, 260), dust: true), width: 200, height: 300)!,
         CGRect(x: 0.15, y: 40.0 / 300, width: 0.7, height: 220.0 / 300), "yellowed paper with a speck", tolerance: 0.02)
    near(MarginFinder.content(gray: page(paper: 6, ink: 230, (20, 30, 180, 270)), width: 200, height: 300)!,
         CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8), "black page")
    check(MarginFinder.content(gray: page(paper: 250, ink: 0, nil), width: 200, height: 300) == nil, "blank page")

    let left = CGRect(x: 0.05, y: 0.1, width: 0.8, height: 0.8), right = CGRect(x: 0.15, y: 0.1, width: 0.8, height: 0.8)
    near(MarginFinder.common([left, right, left, right]), CGRect(x: 0.035, y: 0.085, width: 0.93, height: 0.83))
    // A full-bleed picture among twenty text pages does not switch the cut off; an empty list changes nothing.
    near(MarginFinder.common(Array(repeating: left, count: 20) + [PageFit.whole]), CGRect(x: 0.035, y: 0.085, width: 0.93, height: 0.83))
    near(MarginFinder.common([]), PageFit.whole)
    let tiny = MarginFinder.common([CGRect(x: 0.45, y: 0.45, width: 0.1, height: 0.1)])
    check(tiny.width >= 0.67 && tiny.height >= 0.67, "never cuts more than the limit, got \(tiny)")
}

func testSheets() {
    let page = CGSize(width: 1400, height: 2000), spread = CGSize(width: 2800, height: 2000), photo = CGSize(width: 3000, height: 2000)
    let comic = [page, page, page, spread, page]
    let auto = Sheets(sizes: comic, dividing: nil)
    check(auto.isDivided && auto.canDivide, "a comic with a spread is divided by itself")
    check(auto.all.map(\.picture) == [0, 1, 2, 3, 3, 4] && auto.all.map(\.half) == [nil, nil, nil, 0, 1, nil], "halves in order: \(auto.all)")
    check(auto.page(ofPicture: 4) == 5 && auto.page(ofPicture: 3) == 3 && auto.picture(at: 4) == 3 && auto.picture(at: 99) == 4, "pages and pictures")
    check(abs(auto.aspect - 2000.0 / 1400) < 0.001, "shape of a page, got \(auto.aspect)")

    let whole = Sheets(sizes: comic, dividing: false)
    check(!whole.isDivided && whole.canDivide && whole.count == 5, "left whole on request")
    for p in 0..<whole.count {
        let there = auto.page(ofPicture: whole.picture(at: p)), back = whole.page(ofPicture: auto.picture(at: there))
        check(back == p, "page \(p) comes back as \(back)")
    }

    let album = Array(repeating: photo, count: 8)
    check(!Sheets(sizes: album, dividing: nil).isDivided, "landscape photographs stay whole")
    check(Sheets(sizes: album, dividing: true).count == 16, "unless the reader asks for it")
    check(!Sheets(sizes: [page, page, page, CGSize(width: 9000, height: 2000)], dividing: true).canDivide, "a long panorama is not two pages")
    let jacket = Sheets(sizes: [spread, page, page, page], dividing: false).aspect
    check(abs(jacket - 2000.0 / 1400) < 0.001, "a wide jacket in front does not make the whole book wide, got \(jacket)")
    check(!Sheets(sizes: [page, page], dividing: true).canDivide, "nothing to divide")
    check(Sheets(sizes: [], dividing: true).count == 0 && Sheets(sizes: [.zero, page], dividing: nil).count == 2, "empty and unreadable pictures")
}
