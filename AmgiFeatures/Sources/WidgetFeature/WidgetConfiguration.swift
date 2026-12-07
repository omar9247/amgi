//
//  WidgetConfiguration.swift
//  WidgetFeature
//
//  Created by Vladimir Gusev on 07.04.2026.
//

import AppIntents
import WidgetKit
import Foundation
import AppCore

struct DeckEntity: AppEntity {
    var id: String        // String(deckId) — Int64 doesn't conform to EntityIdentifier
    var name: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Module"
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    static let defaultQuery = DeckEntityQuery()
}

struct DeckEntityQuery: EntityStringQuery {
    var snapshots: @Sendable () -> [WidgetSnapshot] = { WidgetSnapshotStore.allSnapshots() }

    func entities(for identifiers: [String]) async throws -> [DeckEntity] {
        let snapshots = self.snapshots()
        return identifiers.compactMap { id in
            if let snapshot = snapshots.first(where: { String($0.deckId) == id }) {
                return DeckEntity(id: id, name: snapshot.deckName)
            }
            // defaultResult() hands out "0" before the first snapshot exists.
            return id == "0" ? DeckEntity(id: "0", name: "All Cards") : nil
        }
    }

    func entities(matching string: String) async throws -> [DeckEntity] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = orderedEntities(from: snapshots())
        guard !query.isEmpty else { return all }
        return all.filter { entity in
            entity.name.localizedCaseInsensitiveContains(query)
                || (entity.id == "0" && "All Decks".localizedCaseInsensitiveContains(query))
        }
    }

    func suggestedEntities() async throws -> [DeckEntity] {
        orderedEntities(from: snapshots())
    }

    func defaultResult() async -> DeckEntity? {
        let snapshots = self.snapshots()
        if let allDecks = snapshots.first(where: { $0.deckId == 0 }) {
            return DeckEntity(id: String(allDecks.deckId), name: allDecks.deckName)
        }
        if let first = snapshots.first {
            return DeckEntity(id: String(first.deckId), name: first.deckName)
        }
        return DeckEntity(id: "0", name: "All Cards")
    }

    private func orderedEntities(from snapshots: [WidgetSnapshot]) -> [DeckEntity] {
        let allCards = snapshots.first(where: { $0.deckId == 0 })
        let modules = snapshots
            .filter { $0.deckId != 0 }
            .sorted { $0.deckName.localizedStandardCompare($1.deckName) == .orderedAscending }
        var result: [DeckEntity] = []
        if let allCards {
            result.append(DeckEntity(id: "0", name: allCards.deckName))
        } else {
            result.append(DeckEntity(id: "0", name: "All Cards"))
        }
        result.append(contentsOf: modules.map { DeckEntity(id: String($0.deckId), name: $0.deckName) })
        return result
    }
}

struct AmgiWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose Module or All Cards"
    static let description = IntentDescription("Select a specific module (deck) or All Cards.")

    @Parameter(title: "Module")
    var deck: DeckEntity?
}

struct AmgiMultiModuleIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose Modules"
    static let description = IntentDescription("Pin up to 4 modules to view today's due cards and progress side by side.")

    @Parameter(title: "Module 1")
    var module1: DeckEntity?

    @Parameter(title: "Module 2")
    var module2: DeckEntity?

    @Parameter(title: "Module 3")
    var module3: DeckEntity?

    @Parameter(title: "Module 4")
    var module4: DeckEntity?

    var selectedModules: [DeckEntity] {
        [module1, module2, module3, module4].compactMap { $0 }
    }
}
