//
//  WidgetIssueView.swift
//  WidgetFeature
//
//  Created by Amgi Contributors.
//

import Foundation
import SwiftUI
import Theme
import WidgetKit

/// Says what is wrong and what to do about it, instead of sample numbers.
struct WidgetIssueView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.palette) private var palette
    let issue: WidgetDataIssue

    private var symbol: String {
        switch issue {
        case .notConnected: "link.badge.plus"
        case .noDecksYet: "rectangle.stack"
        }
    }

    private var title: String {
        switch issue {
        case .notConnected: "Can\u{2019}t reach your decks"
        case .noDecksYet: "No decks yet"
        }
    }

    private var message: String {
        switch issue {
        case .notConnected: "Amgi was signed without its App Group. See Settings \u{203A} Widgets & Sideload."
        case .noDecksYet: "Open Amgi once to load your decks here."
        }
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                Image(systemName: symbol)
                    .amgiFont(.body)
            case .accessoryInline:
                Label(title, systemImage: symbol)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(title).amgiFont(.captionBold).lineLimit(1)
                    Text(message).amgiFont(.micro).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                    Image(systemName: symbol)
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.accent)
                    Spacer(minLength: 0)
                    Text(title)
                        .amgiFont(.captionBold)
                        .foregroundStyle(palette.textPrimary)
                    Text(message)
                        .amgiFont(.micro)
                        .foregroundStyle(palette.textSecondary)
                        .minimumScaleFactor(0.8)
                }
                .padding(AmgiSpacing.md + 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(message)")
        .widgetURL(URL(string: "amgi://study"))
    }
}
