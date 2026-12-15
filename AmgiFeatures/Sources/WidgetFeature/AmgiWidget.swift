//
//  AmgiWidget.swift
//  WidgetFeature
//
//  Created by Vladimir Gusev on 07.04.2026.
//

import WidgetKit
public import SwiftUI
import Theme

public struct AmgiWidget: Widget {
    let kind = "AmgiWidget"

    public init() {}

    public var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: AmgiWidgetIntent.self,
            provider: WidgetTimelineProvider()
        ) { entry in
            AmgiWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Study Progress")
        .description("Choose a specific module or All Cards to see today's due cards and progress.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
        ])
    }
}

struct AmgiWidgetEntryView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: WidgetEntry

    var body: some View {
        let palette = ThemeManager.shared.palette(for: colorScheme)
        Group {
            if let issue = entry.issue {
                WidgetIssueView(issue: issue)
            } else {
                content
            }
        }
        .containerBackground(palette.surface, for: .widget)
        .environment(\.palette, palette)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .systemSmall:
            SmallWidgetView(snapshot: entry.snapshot)
        case .systemMedium:
            MediumWidgetView(snapshot: entry.snapshot)
        case .systemLarge:
            LargeWidgetView(snapshot: entry.snapshot)
        case .accessoryCircular:
            AccessoryCircularWidgetView(snapshot: entry.snapshot)
        case .accessoryRectangular:
            AccessoryRectangularWidgetView(snapshot: entry.snapshot)
        case .accessoryInline:
            AccessoryInlineWidgetView(snapshot: entry.snapshot)
        default:
            SmallWidgetView(snapshot: entry.snapshot)
        }
    }
}
