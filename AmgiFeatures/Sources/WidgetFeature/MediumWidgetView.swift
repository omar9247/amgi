//
//  MediumWidgetView.swift
//  WidgetFeature
//
//  Created by Vladimir Gusev on 07.04.2026.
//

import Foundation
import SwiftUI
import WidgetKit
import Theme
import AppCore

struct MediumWidgetView: View {
    @Environment(\.palette) private var palette
    let snapshot: WidgetSnapshot

    var body: some View {
        HStack(spacing: AmgiSpacing.lg) {
            // Left: module header + due hero + mastery progress
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: AmgiSpacing.xs) {
                    Text(snapshot.displayModuleName)
                        .amgiFont(.captionBold)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    StreakLabel(days: snapshot.streak, compact: true)
                }

                Spacer(minLength: 0)

                DueHero(totalDue: snapshot.totalDue, size: 46)

                Spacer(minLength: 0)

                if snapshot.hasMasteryData {
                    VStack(alignment: .leading, spacing: AmgiSpacing.xxs + 1) {
                        HStack {
                            Text("Mastery")
                                .amgiFont(.micro)
                                .foregroundStyle(palette.textTertiary)
                            Spacer()
                            Text("\(Int((snapshot.masteryFraction * 100).rounded()))% (\(snapshot.learnedCardsCount)/\(snapshot.totalCards ?? 0))")
                                .amgiFont(.micro, .monospacedDigits)
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                        LinearProgressBar(fraction: snapshot.masteryFraction, tint: palette.cardStateMature, height: 4)
                    }
                } else {
                    Text(snapshot.deckName)
                        .amgiFont(.micro)
                        .foregroundStyle(palette.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(palette.separator)
                .frame(width: 1)

            // Right: today's progress bar + card breakdown
            VStack(alignment: .leading, spacing: AmgiSpacing.xs + 2) {
                VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                    HStack {
                        Text("Today")
                            .amgiFont(.micro)
                            .foregroundStyle(palette.textTertiary)
                        Spacer()
                        Text("\(snapshot.reviewedToday)/\(snapshot.todayTotal) (\(Int((snapshot.todayProgressFraction * 100).rounded()))%)")
                            .amgiFont(.micro, .monospacedDigits)
                            .foregroundStyle(palette.accent)
                    }
                    LinearProgressBar(fraction: snapshot.todayProgressFraction, height: 6)
                }

                Rectangle()
                    .fill(palette.separator)
                    .frame(height: 1)

                CountLegendRow(color: palette.cardStateNew, label: "New", count: snapshot.newCount)
                CountLegendRow(color: palette.cardStateLearning, label: "Learn", count: snapshot.learnCount)
                CountLegendRow(color: palette.cardStateReview, label: "Review", count: snapshot.reviewCount)
            }
            .frame(minWidth: 126, maxWidth: 148)
        }
        .padding(AmgiSpacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(URL(string: "amgi://review?deckId=\(snapshot.deckId)"))
    }
}

#if DEBUG
#Preview {
    WidgetPreviewFrame(width: 364, height: 170) {
        MediumWidgetView(snapshot: .placeholder)
    }
}
#endif
