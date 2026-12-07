//
//  LockScreenWidgetViews.swift
//  WidgetFeature
//
//  Created by Amgi Contributors.
//

import AppCore
import Foundation
import SwiftUI
import Theme
import WidgetKit

struct AccessoryCircularWidgetView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        Gauge(value: snapshot.todayProgressFraction) {
            Text(snapshot.displayModuleName)
        } currentValueLabel: {
            Text("\(snapshot.totalDue)")
                .amgiFont(size: 16, weight: .bold, relativeTo: .title3)
                .monospacedDigit()
                .minimumScaleFactor(0.6)
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetURL(URL(string: "amgi://review?deckId=\(snapshot.deckId)"))
    }
}

struct AccessoryRectangularWidgetView: View {
    @Environment(\.palette) private var palette
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xxs + 1) {
            HStack {
                Text(snapshot.displayModuleName)
                    .amgiFont(.captionBold)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if snapshot.hasMasteryData {
                    Text("\(Int((snapshot.masteryFraction * 100).rounded()))%")
                        .amgiFont(.micro, .monospacedDigits)
                        .foregroundStyle(palette.textSecondary)
                }
            }

            Text("\(snapshot.totalDue) due · \(snapshot.reviewedToday) done")
                .amgiFont(.micro, .monospacedDigits)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)

            Gauge(value: snapshot.todayProgressFraction) { EmptyView() }
                .gaugeStyle(.accessoryLinearCapacity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(URL(string: "amgi://review?deckId=\(snapshot.deckId)"))
    }
}

struct AccessoryInlineWidgetView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let pct = Int((snapshot.todayProgressFraction * 100).rounded())
        Text("\(snapshot.displayModuleName): \(snapshot.totalDue) due · \(pct)%")
            .widgetURL(URL(string: "amgi://review?deckId=\(snapshot.deckId)"))
    }
}
