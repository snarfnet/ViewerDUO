import SwiftUI

/// The results of the last search, kept while stepping through them on the page.
struct SearchTrail {
    var query: String
    var hits: [SearchHit]
    var index: Int
    var hit: SearchHit? { hits.indices.contains(index) ? hits[index] : nil }
}

struct SearchSheet: View {
    @EnvironmentObject var settings: DuoSettings
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: CurlController
    /// What was searched last time; the list comes back as it was left.
    let previous: SearchTrail?
    /// Words to look for right away.
    var initial: String?
    let onSelect: (SearchTrail) -> Void
    @State private var query = ""
    @State private var results: [SearchHit] = []
    @State private var searched = ""
    @State private var searching = false
    @FocusState private var focused: Bool

    var body: some View {
        let desk = settings.desk
        NavigationStack {
            VStack(spacing: 0) {
                field
                if searching {
                    ProgressView().padding()
                    Spacer()
                } else if !controller.supportsSearch {
                    Text(L10n.searchUnavailable).foregroundStyle(.secondary).padding()
                    Spacer()
                } else if !searched.isEmpty && results.isEmpty {
                    Text(L10n.noResults).foregroundStyle(.secondary).padding()
                    Spacer()
                } else {
                    list(desk)
                }
            }
            .onDesk(desk)
            .navigationTitle(L10n.search)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L10n.done) { dismiss() } }
            }
            .onAppear(perform: begin)
        }
        .tint(desk.accent)
        .preferredColorScheme(desk.isDark ? .dark : .light)
    }

    private var field: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L10n.searchPlaceholder, text: $query)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { run() }
            if !query.isEmpty {
                Button { query = ""; results = []; searched = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .accessibilityLabel(L10n.t("消去", "Clear"))
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(settings.desk.row))
        .padding(16)
    }

    private func list(_ desk: DeskStyle) -> some View {
        List {
            if !results.isEmpty {
                Text(L10n.t("\(results.count)件", "\(results.count) matches")).font(.caption).foregroundStyle(.secondary).listRowBackground(Color.clear)
            }
            ForEach(Array(results.enumerated()), id: \.element.id) { i, hit in
                Button { onSelect(SearchTrail(query: searched, hits: results, index: i)) } label: {
                    HStack(alignment: .top) {
                        Text(marked(hit.snippet, accent: desk.accent)).font(DuoFont.passage(14)).lineLimit(3)
                        Spacer()
                        Text("\(hit.page + 1)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
    }

    /// The snippet with the found words standing out.
    private func marked(_ snippet: String, accent: Color) -> AttributedString {
        var out = AttributedString(snippet)
        out.foregroundColor = .primary
        var from = out.startIndex
        while from < out.endIndex, let r = out[from...].range(of: searched, options: [.caseInsensitive, .diacriticInsensitive]) {
            out[r].foregroundColor = accent
            out[r].backgroundColor = accent.opacity(0.18)
            from = r.upperBound
        }
        return out
    }

    private func begin() {
        if let initial {
            query = initial
            run()
        } else if let previous {
            query = previous.query
            results = previous.hits
            searched = previous.query
        } else {
            focused = true
        }
    }

    private func run() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searching = true
        controller.search(q) { hits in
            results = hits
            searched = q
            searching = false
        }
    }
}
