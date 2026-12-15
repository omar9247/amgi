//
//  MultiModuleWidget.swift
//  WidgetFeature
//
//  Created by Amgi Contributors.
//

import AppCore
import AppIntents
import Foundation
public import SwiftUI
import Theme
import WidgetKit

public struct AmgiMultiModuleWidget: Widget {
    let kind = "AmgiMultiModuleWidget"

    public init() {}

    public var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: AmgiMultiModuleIntent.self,
            provider: MultiModuleTimelineProvider()
        ) { entry in
            MultiModuleWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Modules Overview")
        .description("Pin multiple modules to see each module's cards due today and progress.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct MultiModuleWidgetEntry: TimelineEntry {
    var date: Date
    var allCards: WidgetSnapshot
    var modules: [WidgetSnapshot]
    var issue: WidgetDataIssue? = nil
}

struct MultiModuleTimelineProvider: AppIntentTimelineProvider {
    typealias Intent = AmgiMultiModuleIntent
    typealias Entry = MultiModuleWidgetEntry

    var allSnapshotsProvider: @Sendable () -> [WidgetSnapshot] = { WidgetSnapshotStore.allSnapshots() }
    var isConnected: @Sendable () -> Bool = { WidgetSnapshotStore.isAvailable }

    func placeholder(in context: Context) -> MultiModuleWidgetEntry {
        MultiModuleWidgetEntry(
            date: Date(),
            allCards: .placeholder,
            modules: [
                WidgetSnapshot(
                    deckId: 1, deckName: "Cardiology", newCount: 4, learnCount: 2, reviewCount: 12,
                    reviewedToday: 14, streak: 7, lastSevenDays: [], snapshotDate: Date(),
                    totalCards: 180, matureCards: 110, youngCards: 34
                ),
                WidgetSnapshot(
                    deckId: 2, deckName: "Neurology", newCount: 3, learnCount: 4, reviewCount: 9,
                    reviewedToday: 8, streak: 5, lastSevenDays: [], snapshotDate: Date(),
                    totalCards: 140, matureCards: 70, youngCards: 26
                ),
                WidgetSnapshot(
                    deckId: 3, deckName: "Pharmacology", newCount: 5, learnCount: 1, reviewCount: 8,
                    reviewedToday: 10, streak: 4, lastSevenDays: [], snapshotDate: Date(),
                    totalCards: 120, matureCards: 55, youngCards: 20
                ),
            ]
        )
    }

    func snapshot(for configuration: AmgiMultiModuleIntent, in context: Context) async -> MultiModuleWidgetEntry {
        let now = Date()
        if let entry = makeEntry(for: configuration, now: now) { return entry }
        // Only the widget gallery may show sample numbers.
        return context.isPreview ? placeholder(in: context) : issueEntry(now: now)
    }

    func timeline(for configuration: AmgiMultiModuleIntent, in context: Context) async -> Timeline<MultiModuleWidgetEntry> {
        let now = Date()
        guard let entry = makeEntry(for: configuration, now: now) else {
            return Timeline(entries: [issueEntry(now: now)], policy: .after(now.addingTimeInterval(3600)))
        }
        return Timeline(entries: [entry], policy: .after(now.addingTimeInterval(3600)))
    }

    private func issueEntry(now: Date) -> MultiModuleWidgetEntry {
        MultiModuleWidgetEntry(
            date: now,
            allCards: .placeholder,
            modules: [],
            issue: .current(isConnected: isConnected())
        )
    }

    func makeEntry(for configuration: AmgiMultiModuleIntent, now: Date) -> MultiModuleWidgetEntry? {
        let all = allSnapshotsProvider()
        guard !all.isEmpty else { return nil }

        let allCardsRaw = all.first(where: { $0.deckId == 0 }) ?? .placeholder
        let allCards = allCardsRaw.projectedEntries(now: now).first?.snapshot ?? allCardsRaw

        var seen = Set<Int64>()
        let chosenIDs = configuration.selectedModules
            .compactMap { Int64($0.id) }
            .filter { seen.insert($0).inserted }
        let modulePool = all.filter { $0.deckId != 0 }

        let selected: [WidgetSnapshot]
        if !chosenIDs.isEmpty {
            let mapped = chosenIDs.compactMap { id -> WidgetSnapshot? in
                if id == 0 { return allCards }
                return modulePool.first(where: { $0.deckId == id })
            }
            selected = mapped
        } else {
            selected = modulePool
                .sorted { $0.totalDue > $1.totalDue }
                .prefix(4)
                .map { $0 }
        }

        let projectedModules = selected.map { snap in
            snap.projectedEntries(now: now).first?.snapshot ?? snap
        }

        return MultiModuleWidgetEntry(
            date: now,
            allCards: allCards,
            modules: projectedModules
        )
    }
}

private struct MultiModuleWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: MultiModuleWidgetEntry

    var body: some View {
        let palette = ThemeManager.shared.palette(for: colorScheme)
        Group {
            if let issue = entry.issue {
                WidgetIssueView(issue: issue)
            } else {
                modules(palette: palette)
            }
        }
        .containerBackground(palette.surface, for: .widget)
        .environment(\.palette, palette)
    }

    private func modules(palette: Palette) -> some View {
        let rowLimit = family == .systemLarge ? 5 : 3
        let rows = Array(entry.modules.prefix(rowLimit))

        return VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            // Header: All Cards summary link
            Link(destination: URL(string: "amgi://review?deckId=0")!) {
                HStack(spacing: AmgiSpacing.sm) {
                    Text("Modules")
                        .amgiFont(.captionBold)
                        .foregroundStyle(palette.textPrimary)

                    Text("\(entry.allCards.totalDue) due")
                        .amgiFont(.micro, .monospacedDigits)
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, AmgiSpacing.xs + 2)
                        .padding(.vertical, AmgiSpacing.xxs)
                        .background(palette.accentSoft, in: Capsule())

                    Spacer(minLength: 0)

                    Text("\(entry.allCards.reviewedToday) done today")
                        .amgiFont(.micro, .monospacedDigits)
                        .foregroundStyle(palette.textTertiary)
                }
            }

            Rectangle()
                .fill(palette.separator)
                .frame(height: 1)

            if rows.isEmpty {
                Spacer(minLength: 0)
                Text("Edit widget to choose modules, or open Amgi to sync your decks.")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                Spacer(minLength: 0)
            } else {
                VStack(spacing: AmgiSpacing.sm) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, snap in
                        if let url = URL(string: "amgi://review?deckId=\(snap.deckId)") {
                            Link(destination: url) {
                                MultiModuleRow(snapshot: snap)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(AmgiSpacing.md + 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct MultiModuleRow: View {
    @Environment(\.palette) private var palette
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xxs + 1) {
            HStack(spacing: AmgiSpacing.sm) {
                Text(snapshot.displayModuleName)
                    .amgiFont(.captionBold)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if snapshot.hasMasteryData {
                    Text("\(Int((snapshot.masteryFraction * 100).rounded()))% mast.")
                        .amgiFont(.micro, .monospacedDigits)
                        .foregroundStyle(palette.textTertiary)
                        .lineLimit(1)
                }

                Text("\(snapshot.totalDue) due")
                    .amgiFont(.captionBold, .monospacedDigits)
                    .foregroundStyle(snapshot.totalDue == 0 ? palette.positive : palette.accent)
                    .lineLimit(1)
            }

            HStack(spacing: AmgiSpacing.sm) {
                LinearProgressBar(fraction: snapshot.todayProgressFraction, height: 4.5)
                Text("\(snapshot.reviewedToday)/\(snapshot.todayTotal)")
                    .amgiFont(.micro, .monospacedDigits)
                    .foregroundStyle(palette.textSecondary)
                    .frame(minWidth: 36, alignment: .trailing)
            }
        }
    }
}
