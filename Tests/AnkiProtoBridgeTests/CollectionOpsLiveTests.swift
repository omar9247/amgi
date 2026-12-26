//
//  CollectionOpsLiveTests.swift
//  AnkiProtoBridgeTests
//
//  Created by Vladimir Gusev on 13.09.2026.
//

import Foundation
import Testing
import AnkiKit
@testable import AnkiProtoBridge
@testable import AnkiBackend

@Suite struct CollectionOpsLiveTests {
    @Test func undoStack_tracksAMutation() throws {
        try withScratchCollection("collection-undo") { backend, _ in
            #expect(try backend.invoke(.hasUndoableAction) == false)

            let names = try backend.invoke(.notetypeNames)
            let basic = try #require(names.first { $0.name == "Basic" })
            var template = try backend.invoke(.newNote(notetypeId: basic.id))
            template.fields[0] = "undo me"
            template.fields[1] = "back"
            try backend.invoke(.addNote(template: template, deckId: DeckID(1)))

            #expect(try backend.invoke(.hasUndoableAction) == true)
            #expect(try backend.invoke(.searchNoteIds(query: "\"undo me\"")).count == 1)

            try backend.invoke(.undoLastAction)
            #expect(try backend.invoke(.searchNoteIds(query: "\"undo me\"")).isEmpty)
        }
    }

    @Test func undoAndRedo_roundTripThroughBackendStatus() throws {
        try withScratchCollection("collection-undo-redo") { backend, _ in
            let names = try backend.invoke(.notetypeNames)
            let basic = try #require(names.first { $0.name == "Basic" })
            var template = try backend.invoke(.newNote(notetypeId: basic.id))
            template.fields[0] = "redo me"
            template.fields[1] = "back"
            try backend.invoke(.addNote(template: template, deckId: DeckID(1)))

            let afterAdd = try backend.invoke(.undoStatus)
            #expect(afterAdd.canUndo)
            #expect(!afterAdd.canRedo)

            try backend.invoke(.undoLastAction)
            let afterUndo = try backend.invoke(.undoStatus)
            #expect(afterUndo.canRedo)
            #expect(try backend.invoke(.searchNoteIds(query: "\"redo me\"")).isEmpty)

            try backend.invoke(.redoLastAction)
            let afterRedo = try backend.invoke(.undoStatus)
            #expect(afterRedo.canUndo)
            #expect(!afterRedo.canRedo)
            #expect(try backend.invoke(.searchNoteIds(query: "\"redo me\"")).count == 1)
        }
    }

    @Test func checkDatabase_reportsACleanCollection() throws {
        try withScratchCollection("collection-check") { backend, _ in
            let problems = try backend.invoke(.checkDatabase)
            #expect(problems.isEmpty)
        }
    }

    @Test func deckConfig_readsThePresetTheDeckUses() throws {
        try withScratchCollection("collection-config") { backend, _ in
            let context = try backend.invoke(.deckConfigsForUpdate(deckId: DeckID(1)))
            let preset = try #require(context.allConfig.first?.config)
            #expect(preset.name == "Default")
            #expect(preset.config.newPerDay == 20, "Anki's stock new/day limit")
            #expect(context.currentDeck?.name == "Default")

            let direct = try backend.invoke(.deckConfig(for: preset.id))
            #expect(direct.id == preset.id)
            #expect(direct.config.newPerDay == preset.config.newPerDay)
        }
    }
}
