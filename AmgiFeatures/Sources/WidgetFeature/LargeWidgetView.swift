//
//  LargeWidgetView.swift
//  WidgetFeature
//
//  Created by Vladimir Gusev on 07.04.2026.
//

import Foundation
import SwiftUI
import WidgetKit
import Theme
import AppCore

struct LargeWidgetView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm + 2) {
            DeckHeader(deckName: snapshot.deckName == "All Decks" ? "All Cards" : snapshot.deckName, streak: snapshot.streak)
            DueHero(totalDue: snapshot.totalDue, axis: .horizontal, size: 46)
            TodayProgress(
                reviewedToday: snapshot.reviewedToday,
                totalDue: snapshot.totalDue,
                fraction: snapshot.todayProgressFraction
            )
            WidgetSeparator()
            CountBreakdown(
                newCount: snapshot.newCount,
                learnCount: snapshot.learnCount,
                reviewCount: snapshot.reviewCount
            )
            if snapshot.hasMasteryData {
                WidgetSeparator()
                MasteryBreakdown(snapshot: snapshot)
            }
            WidgetSeparator()
            WeekChart(counts: snapshot.lastSevenDays, endingOn: snapshot.snapshotDate)
        }
        .padding(AmgiSpacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(URL(string: "amgi://review?deckId=\(snapshot.deckId)"))
    }
}

// MARK: - Sections

private struct DeckHeader: View {
    @Environment(\.palette) private var palette
    let deckName: String
    let streak: Int

    var body: some View {
        HStack {
            Text(deckName)
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            StreakLabel(days: streak)
        }
    }
}

private struct TodayProgress: View {
    @Environment(\.palette) private var palette
    let reviewedToday: Int
    let totalDue: Int
    let fraction: Double

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            LinearProgressBar(fraction: fraction, height: 7)
                .accessibilityHidden(true)
            HStack {
                Text("\(reviewedToday) reviewed today · \(totalDue) remaining")
                    .amgiFont(.micro, .monospacedDigits)
                    .foregroundStyle(palette.textTertiary)
                Spacer()
                Text("\(Int((fraction * 100).rounded()))%")
                    .amgiFont(.micro, .monospacedDigits)
                    .foregroundStyle(palette.accent)
            }
        }
    }
}

private struct MasteryBreakdown: View {
    @Environment(\.palette) private var palette
    let snapshot: WidgetSnapshot

    private var total: CGFloat { CGFloat(max(1, snapshot.totalCards ?? 1)) }

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            HStack {
                Text("MODULE MASTERY")
                    .amgiFont(size: 11, weight: .medium, tracking: 1.4, relativeTo: .caption2)
                    .foregroundStyle(palette.textTertiary)
                Spacer()
                Text("\(Int((snapshot.masteryFraction * 100).rounded()))% learned · \(snapshot.learnedCardsCount)/\(snapshot.totalCards ?? 0)")
                    .amgiFont(.micro, .monospacedDigits)
                    .foregroundStyle(palette.textSecondary)
            }

            GeometryReader { geo in
                let matureW = geo.size.width * CGFloat(snapshot.matureCards ?? 0) / total
                let youngW = geo.size.width * CGFloat(snapshot.youngCards ?? 0) / total
                let learningW = geo.size.width * CGFloat(snapshot.learningCards ?? 0) / total
                let unseenW = max(0, geo.size.width - matureW - youngW - learningW)

                HStack(spacing: 1) {
                    if matureW > 0 { Rectangle().fill(palette.cardStateMature).frame(width: matureW) }
                    if youngW > 0 { Rectangle().fill(palette.cardStateReview).frame(width: youngW) }
                    if learningW > 0 { Rectangle().fill(palette.cardStateLearning).frame(width: learningW) }
                    if unseenW > 0 { Rectangle().fill(palette.separator).frame(width: unseenW) }
                }
                .clipShape(Capsule())
            }
            .frame(height: 6)
        }
    }
}

private struct WidgetSeparator: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Rectangle()
            .fill(palette.separator)
            .frame(height: 1)
    }
}

private struct CountBreakdown: View {
    @Environment(\.palette) private var palette
    let newCount: Int
    let learnCount: Int
    let reviewCount: Int

    var body: some View {
        HStack(spacing: 0) {
            column(color: palette.cardStateNew, label: "New", count: newCount)
            column(color: palette.cardStateLearning, label: "Learn", count: learnCount)
            column(color: palette.cardStateReview, label: "Review", count: reviewCount)
        }
        .frame(maxWidth: .infinity)
    }

    private func column(color: Color, label: String, count: Int) -> some View {
        VStack(spacing: AmgiSpacing.xxs) {
            Text("\(count)")
                .amgiFont(size: 20, weight: .semibold, tracking: -0.3, relativeTo: .title2)
                .monospacedDigit()
                .foregroundStyle(color)
            Text(label)
                .amgiFont(.micro)
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct WeekChart: View {
    @Environment(\.palette) private var palette
    let counts: [Int]
    let endingOn: Date

    private var chartMax: Int { counts.max() ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs + 2) {
            Text("LAST 7 DAYS")
                .amgiFont(size: 11, weight: .medium, tracking: 1.5, relativeTo: .caption2)
                .foregroundStyle(palette.textTertiary)

            GeometryReader { geo in
                HStack(alignment: .bottom, spacing: AmgiSpacing.xs) {
                    ForEach(Array(counts.enumerated()), id: \.offset) { index, count in
                        bar(count: count, isToday: index == counts.count - 1, in: geo.size.height)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }

            HStack(spacing: AmgiSpacing.xs) {
                ForEach(counts.indices, id: \.self) { index in
                    Text(dayLabel(index))
                        .amgiFont(.micro)
                        .foregroundStyle(
                            index == counts.count - 1 ? palette.textSecondary : palette.textTertiary
                        )
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reviews in the last 7 days")
        .accessibilityValue(
            counts.enumerated()
                .map { "\(dayLabel($0.offset)) \($0.element)" }
                .formatted(.list(type: .and))
        )
    }

    private func bar(count: Int, isToday: Bool, in available: CGFloat) -> some View {
        let fraction = chartMax > 0 ? CGFloat(count) / CGFloat(chartMax) : 0
        return RoundedRectangle(cornerRadius: AmgiRadius.small / 2, style: .continuous)
            .fill(palette.accent.opacity(count == 0 ? 0.2 : (isToday ? 1 : 0.55)))
            .frame(maxWidth: .infinity)
            .frame(height: count == 0 ? 2 : max(4, available * fraction))
    }

    private func dayLabel(_ index: Int) -> String {
        let calendar = Calendar.current
        let offset = index - (counts.count - 1)
        let day = calendar.date(byAdding: .day, value: offset, to: endingOn) ?? endingOn
        return calendar.veryShortWeekdaySymbols[calendar.component(.weekday, from: day) - 1]
    }
}

#if DEBUG
#Preview {
    WidgetPreviewFrame(width: 364, height: 382) {
        LargeWidgetView(snapshot: .placeholder)
    }
}
#endif
