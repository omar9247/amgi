import Foundation
import Testing
import AppCore
@testable import WidgetFeature

struct WidgetConfigurationTests {
    private let empty = DeckEntityQuery(snapshots: { [] })

    @Test
    func allCardsResolvesBeforeFirstSnapshot() async throws {
        let entities = try await empty.entities(for: ["0"])
        #expect(entities.map(\.id) == ["0"])
        #expect(entities.first?.name == "All Cards")
    }

    @Test
    func snapshotBackedDecksResolveInOrderAndSkipUnknown() async throws {
        let query = DeckEntityQuery(snapshots: { [
            WidgetSnapshot(deckId: 0, deckName: "Everything", newCount: 0, learnCount: 0, reviewCount: 0,
                           reviewedToday: 0, streak: 0, lastSevenDays: [], snapshotDate: .now),
            WidgetSnapshot(deckId: 42, deckName: "Japanese", newCount: 0, learnCount: 0, reviewCount: 0,
                           reviewedToday: 0, streak: 0, lastSevenDays: [], snapshotDate: .now),
        ] })
        let entities = try await query.entities(for: ["42", "7", "0"])
        #expect(entities.map(\.id) == ["42", "0"])
        #expect(entities.map(\.name) == ["Japanese", "Everything"])
    }

    @Test
    func searchMatchesSpecificModulesAndAllCards() async throws {
        let query = DeckEntityQuery(snapshots: { [
            WidgetSnapshot(deckId: 0, deckName: "All Cards", newCount: 0, learnCount: 0, reviewCount: 0,
                           reviewedToday: 0, streak: 0, lastSevenDays: [], snapshotDate: .now),
            WidgetSnapshot(deckId: 10, deckName: "Medicine::Cardiology", newCount: 5, learnCount: 2, reviewCount: 8,
                           reviewedToday: 3, streak: 2, lastSevenDays: [], snapshotDate: .now),
            WidgetSnapshot(deckId: 20, deckName: "Medicine::Neurology", newCount: 4, learnCount: 1, reviewCount: 6,
                           reviewedToday: 2, streak: 1, lastSevenDays: [], snapshotDate: .now),
        ] })
        let cardio = try await query.entities(matching: "cardio")
        #expect(cardio.map(\.id) == ["10"])

        let allMatches = try await query.entities(matching: "All Decks")
        #expect(allMatches.map(\.id) == ["0"])
    }

    @Test
    func multiModuleProviderPicksSelectedOrTopDueModules() throws {
        let now = Date()
        let snapshots = [
            WidgetSnapshot(deckId: 0, deckName: "All Cards", newCount: 5, learnCount: 2, reviewCount: 10,
                           reviewedToday: 8, streak: 4, lastSevenDays: [], snapshotDate: now),
            WidgetSnapshot(deckId: 1, deckName: "Cardiology", newCount: 2, learnCount: 1, reviewCount: 5,
                           reviewedToday: 4, streak: 3, lastSevenDays: [], snapshotDate: now),
            WidgetSnapshot(deckId: 2, deckName: "Neurology", newCount: 3, learnCount: 1, reviewCount: 5,
                           reviewedToday: 4, streak: 2, lastSevenDays: [], snapshotDate: now),
        ]
        let provider = MultiModuleTimelineProvider(allSnapshotsProvider: { snapshots })
        let intent = AmgiMultiModuleIntent()
        intent.module1 = DeckEntity(id: "2", name: "Neurology")

        let selectedEntry = provider.makeEntry(for: intent, now: now)
        #expect(selectedEntry?.modules.map(\.deckId) == [2])

        let autoIntent = AmgiMultiModuleIntent()
        let autoEntry = provider.makeEntry(for: autoIntent, now: now)
        #expect(autoEntry?.modules.count == 2)
        #expect(autoEntry?.modules.first?.deckId == 2)
    }

    @Test
    func unknownDeckIsOmitted() async throws {
        #expect(try await empty.entities(for: ["42", String(Int64.max), "not-a-deck"]).isEmpty)
    }
}
