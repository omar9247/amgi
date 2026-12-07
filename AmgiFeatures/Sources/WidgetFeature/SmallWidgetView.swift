//
//  SmallWidgetView.swift
//  WidgetFeature
//
//  Created by Vladimir Gusev on 07.04.2026.
//

import Foundation
import SwiftUI
import WidgetKit
import Theme
import AppCore

struct SmallWidgetView: View {
    @Environment(\.palette) private var palette
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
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

            HStack(alignment: .center, spacing: AmgiSpacing.sm) {
                DueHero(totalDue: snapshot.totalDue, size: 42)
                    .frame(maxWidth: .infinity, alignment: .leading)

                TodayProgressRing(fraction: snapshot.todayProgressFraction, diameter: 44, lineWidth: 5)
            }

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                HStack(spacing: AmgiSpacing.xs) {
                    Text("\(snapshot.reviewedToday) done")
                        .amgiFont(.micro, .monospacedDigits)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)

                    if snapshot.hasMasteryData {
                        Spacer(minLength: 0)
                        Text("\(Int((snapshot.masteryFraction * 100).rounded()))% mastered")
                            .amgiFont(.micro, .monospacedDigits)
                            .foregroundStyle(palette.textTertiary)
                            .lineLimit(1)
                    }
                }

                LinearProgressBar(fraction: snapshot.todayProgressFraction, height: 5)
            }
        }
        .padding(AmgiSpacing.md + 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(URL(string: "amgi://review?deckId=\(snapshot.deckId)"))
    }
}

#if DEBUG
#Preview {
    WidgetPreviewFrame(width: 170, height: 170) {
        SmallWidgetView(snapshot: .placeholder)
    }
}
#endif
