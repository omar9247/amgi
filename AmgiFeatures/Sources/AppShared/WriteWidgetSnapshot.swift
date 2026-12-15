//
//  WriteWidgetSnapshot.swift
//  AppShared
//
//  Created by Vladimir Gusev on 07.04.2026.
//

import OSLog
import AppCore
import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import WidgetKit

/// Fetches current deck data + streak + mastery stats, writes per-deck snapshot
/// files and the deduplicated All Cards aggregate to the App Group container,
/// then signals WidgetKit to reload all timelines.
public func writeWidgetSnapshot() async {
    if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
        return
    }

    guard WidgetSnapshotStore.isAvailable else {
        Log.widget.error("No shared container: the app was signed without its App Group")
        return
    }

    @Dependency(\.deckClient) var deckClient
    @Dependency(\.statsClient) var statsClient

    do {
        // 1. Fetch hierarchical deck tree so top-level totals never double-count subdecks,
        // while still emitting individual snapshots for every deck and subdeck/module.
        let tree = try? await deckClient.fetchTree()
        let decks: [DeckInfo]
        let rootCountsSource: [DeckCounts]
        if let tree {
            decks = tree.sortedByName
            rootCountsSource = tree.map(\.counts)
        } else {
            let flat = try await deckClient.fetchAll()
            decks = flat
            rootCountsSource = flat.map(\.counts)
        }

        defer {
            WidgetSnapshotStore.removeSnapshots(notIn: Set([0] + decks.map(\.id.rawValue)))
            WidgetCenter.shared.reloadAllTimelines()
        }

        // Publish every deck with its live counts before the per-deck graphs
        // below. Those take one engine call per deck, and iOS may suspend the
        // app partway through, which used to leave decks missing from the
        // widget's deck picker.
        try publishCounts(decks: decks, rootCounts: rootCountsSource, now: Date())
        WidgetCenter.shared.reloadAllTimelines()

        // 2. Fetch 28-day global stats graph for All Cards
        let globalGraphs = try await statsClient.fetchGraphs("", 28)

        let globalStreak = StreakCalculator.streak(reviews: globalGraphs.reviews.count)
        let globalLastSeven = StreakCalculator.lastNDaysTotals(
            reviews: globalGraphs.reviews.count, days: 7
        )
        let globalReviewedToday = globalGraphs.today.answerCount
        let globalCardCounts = resolvedCardCounts(globalGraphs.cardCounts)

        let now = Date()
        let rolloverHour = globalGraphs.rolloverHour
        let dayZero = AnkiDay.start(of: now, rolloverHour: rolloverHour)

        // 3. Write All Cards aggregate snapshot (deckId = 0) using top-level tree counts
        let aggregateBase = WidgetSnapshot.DayCounts(
            newCount: rootCountsSource.reduce(0) { $0 + $1.newCount },
            learnCount: rootCountsSource.reduce(0) { $0 + $1.learnCount },
            reviewCount: rootCountsSource.reduce(0) { $0 + $1.reviewCount }
        )
        let allDecksSnapshot = WidgetSnapshot(
            deckId: 0,
            deckName: "All Cards",
            newCount: aggregateBase.newCount,
            learnCount: aggregateBase.learnCount,
            reviewCount: aggregateBase.reviewCount,
            reviewedToday: globalReviewedToday,
            streak: globalStreak,
            lastSevenDays: globalLastSeven,
            snapshotDate: now,
            forecast: WidgetSnapshot.Forecast(
                rolloverHour: rolloverHour,
                dayZero: dayZero,
                days: forecastDays(base: aggregateBase, futureDue: globalGraphs.futureDue.futureDue),
                futureDue: globalGraphs.futureDue.futureDue
            ),
            totalCards: globalCardCounts.total,
            matureCards: globalCardCounts.mature,
            youngCards: globalCardCounts.young,
            learningCards: globalCardCounts.learn + globalCardCounts.relearn,
            unseenCards: globalCardCounts.newCards
        )
        try WidgetSnapshotStore.write(allDecksSnapshot)

        // 4. Write per-module snapshots with each module's own today count, streak,
        // 7-day trend, mastery card counts, and forecast.
        for deck in decks {
            let base = WidgetSnapshot.DayCounts(
                newCount: deck.counts.newCount,
                learnCount: deck.counts.learnCount,
                reviewCount: deck.counts.reviewCount
            )
            let deckGraphs = try? await statsClient.fetchGraphs(deckSearch(deck.name), 28)

            let reviewedToday = deckGraphs?.today.answerCount ?? 0
            let streak = deckGraphs.map { StreakCalculator.streak(reviews: $0.reviews.count) } ?? 0
            let lastSevenDays = deckGraphs.map {
                StreakCalculator.lastNDaysTotals(reviews: $0.reviews.count, days: 7)
            } ?? Array(repeating: 0, count: 7)

            let deckCardCounts = deckGraphs.map { resolvedCardCounts($0.cardCounts) }
            let storedForecast = WidgetSnapshotStore.read(deckId: deck.id.rawValue)?.forecast
            let deckFutureDue = deckGraphs?.futureDue.futureDue ?? storedForecast?.futureDue

            let snapshot = WidgetSnapshot(
                deckId: deck.id.rawValue,
                deckName: deck.name,
                newCount: base.newCount,
                learnCount: base.learnCount,
                reviewCount: base.reviewCount,
                reviewedToday: reviewedToday,
                streak: streak,
                lastSevenDays: lastSevenDays,
                snapshotDate: now,
                forecast: deckFutureDue.map { futureDue in
                    WidgetSnapshot.Forecast(
                        rolloverHour: rolloverHour,
                        dayZero: dayZero,
                        days: forecastDays(base: base, futureDue: futureDue),
                        futureDue: futureDue
                    )
                },
                totalCards: deckCardCounts?.total,
                matureCards: deckCardCounts?.mature,
                youngCards: deckCardCounts?.young,
                learningCards: deckCardCounts.map { $0.learn + $0.relearn },
                unseenCards: deckCardCounts?.newCards
            )
            try WidgetSnapshotStore.write(snapshot)
        }
    } catch {
        Log.widget.error("Failed: \(error)")
    }
}

private func publishCounts(decks: [DeckInfo], rootCounts: [DeckCounts], now: Date) throws {
    let total = WidgetSnapshot.DayCounts(
        newCount: rootCounts.reduce(0) { $0 + $1.newCount },
        learnCount: rootCounts.reduce(0) { $0 + $1.learnCount },
        reviewCount: rootCounts.reduce(0) { $0 + $1.reviewCount }
    )
    try WidgetSnapshotStore.write(countsSnapshot(deckId: 0, name: "All Cards", counts: total, now: now))
    for deck in decks {
        let counts = WidgetSnapshot.DayCounts(
            newCount: deck.counts.newCount,
            learnCount: deck.counts.learnCount,
            reviewCount: deck.counts.reviewCount
        )
        try WidgetSnapshotStore.write(
            countsSnapshot(deckId: deck.id.rawValue, name: deck.name, counts: counts, now: now)
        )
    }
}

/// The stored snapshot rolled forward to today with fresh due counts. Progress
/// and mastery keep their last known values until the graphs arrive.
private func countsSnapshot(
    deckId: Int64, name: String, counts: WidgetSnapshot.DayCounts, now: Date
) -> WidgetSnapshot {
    let stored = WidgetSnapshotStore.read(deckId: deckId)
    var snapshot = stored?.projectedEntries(now: now).first?.snapshot ?? WidgetSnapshot(
        deckId: deckId, deckName: name, newCount: 0, learnCount: 0, reviewCount: 0,
        reviewedToday: 0, streak: 0, lastSevenDays: Array(repeating: 0, count: 7), snapshotDate: now
    )
    snapshot.deckName = name
    snapshot.newCount = counts.newCount
    snapshot.learnCount = counts.learnCount
    snapshot.reviewCount = counts.reviewCount
    snapshot.snapshotDate = now
    // A forecast counts days from its own day zero, so an older one would be
    // projected a second time when the widget reads it.
    snapshot.forecast = stored?.forecast.flatMap { forecast in
        guard let futureDue = forecast.futureDue,
              AnkiDay.start(of: now, rolloverHour: forecast.rolloverHour) == forecast.dayZero
        else { return nil }
        var updated = forecast
        updated.days = forecastDays(base: counts, futureDue: futureDue)
        return updated
    }
    return snapshot
}

private func resolvedCardCounts(_ series: CardCountsSeries) -> CardCountsSeries.Counts {
    series.excludingInactive.total > 0 ? series.excludingInactive : series.includingInactive
}

/// Due counts for the write day plus the next `horizon` Anki-days, assuming
/// no reviews happen in between: unfinished learn/review cards carry over,
/// and each day adds its future-due bucket.
private func forecastDays(
    base: WidgetSnapshot.DayCounts,
    futureDue: [Int: Int],
    horizon: Int = 7
) -> [WidgetSnapshot.DayCounts] {
    var days = [base]
    var carriedReviews = base.learnCount + base.reviewCount
    for day in 1...horizon {
        carriedReviews += futureDue[day] ?? 0
        days.append(WidgetSnapshot.DayCounts(
            newCount: base.newCount,
            learnCount: 0,
            reviewCount: carriedReviews
        ))
    }
    return days
}

/// Anki search string matching one deck (and its subdecks) by name.
private func deckSearch(_ name: String) -> String {
    DeckSearch.term(name)
}
