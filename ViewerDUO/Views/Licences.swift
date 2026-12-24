import SwiftUI

/// The notices that come with what others have made and this app uses.
enum Licences {
    struct Notice: Identifiable {
        let id: String
        let what: String
        let whose: String
        let text: String
    }

    static var all: [Notice] {
        [Notice(id: "hand", what: L10n.t("ページをめくる手の形", "The shape of the hand that turns the page"),
                whose: "WebXR Input Profiles “generic-hand” — MIT License, Copyright (c) 2019 Amazon", text: mit(next: true)),
         Notice(id: "unrar.swift", what: L10n.t("RAR をひらく部品", "Opening RAR archives"),
                whose: "Unrar.swift — MIT License, Copyright (c) 2021 mtgto", text: mit(next: false)),
         Notice(id: "unrar", what: L10n.t("RAR をひらく部品", "Opening RAR archives"),
                whose: "UnRAR — Alexander L. Roshal", text: unrar)]
    }

    /// `next`: the wording that also names "the next paragraph".
    private static func mit(next: Bool) -> String {
        """
        Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated \
        documentation files (the "Software"), to deal in the Software without restriction, including without limitation \
        the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and \
        to permit persons to whom the Software is furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice \(next ? "(including the next paragraph) " : "")shall be \
        included in all copies or substantial portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO \
        THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE \
        AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF \
        CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER \
        DEALINGS IN THE SOFTWARE.
        """
    }

    private static let unrar = """
        UnRAR source code may be used in any software to handle RAR archives without limitations free of charge, but \
        cannot be used to develop RAR (WinRAR) compatible archiver and to re-create RAR compression algorithm, which is \
        proprietary. Distribution of modified UnRAR source code in separate form or as a part of other software is \
        permitted, provided that full text of this paragraph, starting from "UnRAR source code" words, is included in \
        license, or in documentation if license is not available, and in source code comments of resulting package.
        """
}

/// One notice in the list of them: who made what, and their terms on request.
struct LicenceRow: View {
    let notice: Licences.Notice
    @State private var open = false

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            Text(notice.text).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(notice.what)
                Text(notice.whose).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
