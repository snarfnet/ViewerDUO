import SwiftUI

struct ReadingDay: Identifiable, Equatable {
    let date: Date
    let seconds: Double
    var id: Date { date }
    var minutes: Int { Int(seconds / 60) }
}

extension ReadingLog {
    /// The last days, oldest first, for the bars.
    func lastDays(_ count: Int) -> [ReadingDay] {
        recent(count).map { ReadingDay(date: $0.date, seconds: $0.day.seconds) }
    }
}

/// Today's minutes on the way to the goal.
struct GoalRing<Content: View>: View {
    let seconds: Double
    let goal: Int
    let desk: DeskStyle
    var line: CGFloat = 6
    @ViewBuilder var content: Content
    @State private var shown = 0.0

    private var share: Double { min(1, seconds / 60 / Double(max(1, goal))) }

    var body: some View {
        ZStack {
            Circle().stroke(desk.accent.opacity(0.24), lineWidth: line)
            Circle()
                .trim(from: 0, to: shown)
                .stroke(desk.accent, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(shown > 0.002 ? 1 : 0)
            content
        }
        .padding(line / 2)
        .onAppear { withAnimation(.easeOut(duration: 0.9).delay(0.1)) { shown = share } }
        .onChange(of: share) { _, s in withAnimation(.easeOut(duration: 0.5)) { shown = s } }
    }
}

/// Days in a row with reading.
struct StreakLabel: View {
    let days: Int
    let desk: DeskStyle

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "flame.fill").font(.system(size: 11)).foregroundStyle(Color(red: 0.93, green: 0.47, blue: 0.20))
            Text(L10n.t("\(days)日連続", "\(days)-day streak")).font(DuoFont.caption(12)).foregroundStyle(desk.ink.opacity(0.85))
        }
    }
}

/// Minutes read on each of the last days, against the goal. Touch a day for its number.
struct WeekBars: View {
    let days: [ReadingDay]
    let goal: Int
    let desk: DeskStyle
    /// On a card: no labels but the days.
    var compact = false
    @State private var picked: Date?

    private var top: Double { max(Double(goal) * 1.2, (days.map(\.seconds).max() ?? 0) / 60, 5) }

    var body: some View {
        GeometryReader { geo in
            let below: CGFloat = 17, above: CGFloat = compact ? 2 : 18, side: CGFloat = compact ? 0 : 56
            let plot = max(10, geo.size.height - below - above)
            let slot = (geo.size.width - side) / CGFloat(max(1, days.count))
            let y = { (minutes: Double) in above + plot * (1 - CGFloat(min(1, minutes / top))) }
            ZStack(alignment: .topLeading) {
                Rectangle().fill(desk.ink.opacity(0.22)).frame(width: geo.size.width - side, height: 0.7).offset(y: above + plot)
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(days) { d in
                        column(d, plot: plot, above: above, below: below).frame(width: slot)
                    }
                }
                Path { p in
                    p.move(to: CGPoint(x: 0, y: y(Double(goal))))
                    p.addLine(to: CGPoint(x: geo.size.width - side, y: y(Double(goal))))
                }
                .stroke(desk.ink.opacity(0.55), style: StrokeStyle(lineWidth: compact ? 1 : 1.5, dash: [6, 4]))
                if !compact {
                    Text(L10n.t("目標\n\(goal)分", "Goal\n\(goal) min"))
                        .font(DuoFont.caption(10)).foregroundStyle(desk.ink.opacity(0.70))
                        .multilineTextAlignment(.leading)
                        .fixedSize()
                        .offset(x: geo.size.width - side + 8, y: y(Double(goal)) - 13)
                }
            }
        }
    }

    private func column(_ d: ReadingDay, plot: CGFloat, above: CGFloat, below: CGFloat) -> some View {
        let today = Calendar.current.isDateInToday(d.date)
        let named = picked == nil ? today : picked == d.date
        let height = max(d.seconds > 0 ? 3 : 0, plot * CGFloat(min(1, d.seconds / 60 / top)))
        // The number stands on its bar, or on the line of the goal if that would run through it.
        let gap = plot * CGFloat(min(1, Double(goal) / top)) - height
        let lift = gap > 0 && gap < 16 ? gap + 1 : 0
        return VStack(spacing: 0) {
            if !compact {
                Text(named && d.seconds > 0 ? L10n.t("\(d.minutes)分", "\(d.minutes)m") : " ")
                    .font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(desk.ink)
                    .fixedSize()
                    .frame(height: above)
                    .offset(y: -lift)
            } else {
                Color.clear.frame(height: above)
            }
            UnevenRoundedRectangle(topLeadingRadius: min(4, height / 2), topTrailingRadius: min(4, height / 2))
                .fill(desk.accent.opacity(picked == nil || named ? 1 : 0.55))
                .frame(width: compact ? 12 : 20, height: height)
            Text(L10n.weekday(d.date))
                .font(.system(size: 10, weight: today ? .bold : .medium, design: .rounded))
                .foregroundStyle(desk.ink.opacity(today ? 0.95 : 0.62))
                .frame(height: below, alignment: .bottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .contentShape(Rectangle())
        .modifier(PickDay(enabled: !compact) { withAnimation(.easeOut(duration: 0.15)) { picked = picked == d.date ? nil : d.date } })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.dayName(d.date))
        .accessibilityValue(L10n.t("\(d.minutes)分", "\(d.minutes) minutes"))
    }
}

/// On a card the whole card is the button; only the full chart answers to single days.
private struct PickDay: ViewModifier {
    let enabled: Bool
    let action: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled { content.onTapGesture(perform: action) } else { content }
    }
}
