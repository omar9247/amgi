//
//  WidgetTimelineProvider.swift
//  WidgetFeature
//
//  Created by Vladimir Gusev on 07.04.2026.
//

import WidgetKit
import Foundation
import AppCore

/// Why a widget has nothing real to show. Rendered as such: sample numbers on
/// the Home Screen are indistinguishable from a widget that is stuck.
enum WidgetDataIssue: Sendable, Equatable {
    /// The install lost the App Group, so the app can't hand decks over.
    case notConnected
    /// Connected, but the app hasn't published any decks yet.
    case noDecksYet

    static func current(isConnected: Bool) -> WidgetDataIssue {
        isConnected ? .noDecksYet : .notConnected
    }
}

struct WidgetEntry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshot
    var issue: WidgetDataIssue? = nil
}

struct WidgetTimelineProvider: AppIntentTimelineProvider {
    typealias Intent = AmgiWidgetIntent
    typealias Entry = WidgetEntry
    var snapshotForDeck: @Sendable (Int64) -> WidgetSnapshot? = { WidgetSnapshotStore.read(deckId: $0) }
    var isConnected: @Sendable () -> Bool = { WidgetSnapshotStore.isAvailable }

    func placeholder(in context: Context) -> WidgetEntry {
        WidgetEntry(date: Date(), snapshot: .placeholder)
    }

    func snapshot(for configuration: AmgiWidgetIntent, in context: Context) async -> WidgetEntry {
        let now = Date()
        guard let snapshot = read(configuration) else {
            // Only the widget gallery may show sample numbers.
            return context.isPreview ? WidgetEntry(date: now, snapshot: .placeholder) : issueEntry(now: now)
        }
        return WidgetEntry(date: now, snapshot: snapshot.projectedEntries(now: now).first?.snapshot ?? snapshot)
    }

    func timeline(for configuration: AmgiWidgetIntent, in context: Context) async -> Timeline<WidgetEntry> {
        timeline(for: configuration, now: Date())
    }

    func timeline(for configuration: AmgiWidgetIntent, now: Date) -> Timeline<WidgetEntry> {
        guard let snapshot = read(configuration) else {
            // No snapshot at all, so nothing to poll for: the app reloads
            // every timeline when it publishes. Retry occasionally regardless.
            return Timeline(
                entries: [issueEntry(now: now)],
                policy: .after(now.addingTimeInterval(3600))
            )
        }

        // The snapshot carries a per-Anki-day forecast; replay it as one
        // entry per rollover boundary. No background execution needed, and a
        // stale file still yields a correct entry for the current Anki-day.
        let entries = snapshot.projectedEntries(now: now).map {
            WidgetEntry(date: $0.date, snapshot: $0.snapshot)
        }
        // With a single entry (no forecast / forecast exhausted) .atEnd would
        // re-invoke immediately in a loop — back off instead.
        let policy: TimelineReloadPolicy =
            entries.count > 1 ? .atEnd : .after(now.addingTimeInterval(3600))
        return Timeline(entries: entries, policy: policy)
    }
}

private extension WidgetTimelineProvider {
    func issueEntry(now: Date) -> WidgetEntry {
        WidgetEntry(date: now, snapshot: .placeholder, issue: .current(isConnected: isConnected()))
    }

    /// Configured deck's snapshot; falls back to the All Decks aggregate when
    /// that deck no longer exists (deleted, or a profile switch).
    func read(_ configuration: AmgiWidgetIntent) -> WidgetSnapshot? {
        let deckId = Int64(configuration.deck?.id ?? "0") ?? 0
        return snapshotForDeck(deckId) ?? snapshotForDeck(0)
    }
}
