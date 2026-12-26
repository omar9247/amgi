import Foundation
import Testing
@testable import AppCore

@Suite struct GestureAndToolbarPreferencesTests {
    @Test func zoneMappingCoversAllNineZones() {
        #expect(GesturePreferences.zone(for: 0.1, normalizedY: 0.1) == .tapTopLeft)
        #expect(GesturePreferences.zone(for: 0.5, normalizedY: 0.1) == .tapTopCenter)
        #expect(GesturePreferences.zone(for: 0.9, normalizedY: 0.1) == .tapTopRight)
        #expect(GesturePreferences.zone(for: 0.1, normalizedY: 0.5) == .tapCenterLeft)
        #expect(GesturePreferences.zone(for: 0.5, normalizedY: 0.5) == .tapCenter)
        #expect(GesturePreferences.zone(for: 0.9, normalizedY: 0.5) == .tapCenterRight)
        #expect(GesturePreferences.zone(for: 0.1, normalizedY: 0.9) == .tapBottomLeft)
        #expect(GesturePreferences.zone(for: 0.5, normalizedY: 0.9) == .tapBottomCenter)
        #expect(GesturePreferences.zone(for: 0.9, normalizedY: 0.9) == .tapBottomRight)
    }

    @Test func zoneMappingClampsOutOfBoundsCoordinates() {
        #expect(GesturePreferences.zone(for: -0.5, normalizedY: -1.0) == .tapTopLeft)
        #expect(GesturePreferences.zone(for: 1.5, normalizedY: 2.0) == .tapBottomRight)
    }

    @Test func gestureBindingsRoundTripAndPreserveDefaults() {
        let updated = GesturePreferences.setting(.suspendCard, for: .tapTopLeft, in: "")
        let decoded = GesturePreferences.decodeBindings(updated)
        #expect(decoded[.tapTopLeft] == .suspendCard)
        #expect(decoded[.swipeLeft] == .answerAgain)
        #expect(decoded[.longPress] == .none)
        #expect(decoded.count == ReviewGestureTrigger.allCases.count)
    }

    @Test func gestureBindingsIgnoreInvalidJSON() {
        let decoded = GesturePreferences.decodeBindings("{not valid json")
        #expect(decoded == GesturePreferences.defaultBindings())
    }

    @Test func toolbarConfigNormalizesDuplicatesAndMissingTools() {
        let messy = ReviewToolbarConfig(
            barTools: [.undo, .undo, .flag],
            menuTools: [.flag, .mark],
            hiddenTools: [.mark, .editNote]
        )
        let clean = messy.normalized()
        #expect(clean.barTools == [.undo, .flag])
        #expect(clean.menuTools.contains(.mark))
        #expect(!clean.hiddenTools.contains(.mark))
        #expect(clean.hiddenTools == [.editNote])

        let total = clean.barTools.count + clean.menuTools.count + clean.hiddenTools.count
        #expect(total == ReviewToolbarTool.allCases.count)
    }

    @Test func toolbarConfigMoveAndPlacementRoundTrip() {
        var config = ReviewToolbarConfig.defaultConfig
        #expect(config.barTools == [.positionCounter, .undo])

        config.setPlacement(.bar, for: .whiteboard)
        #expect(config.placement(of: .whiteboard) == .bar)
        config.moveBarTool(from: 2, direction: -1)
        #expect(config.barTools == [.positionCounter, .whiteboard, .undo])

        config.setPlacement(.hidden, for: .deleteNote)
        #expect(config.placement(of: .deleteNote) == .hidden)

        let raw = ReviewToolbarPreferences.encode(config)
        #expect(ReviewToolbarPreferences.decode(raw) == config)
    }

    @Test func promotingToBarDoesNotDuplicateExistingBarTool() {
        let first = ReviewToolbarPreferences.promotingToBar(.whiteboard, in: "")
        let second = ReviewToolbarPreferences.promotingToBar(.whiteboard, in: first)
        let config = ReviewToolbarPreferences.decode(second)
        #expect(config.barTools.filter { $0 == .whiteboard }.count == 1)
    }

    @Test func redoToolAndShortcutActionRoundTrip() {
        let raw = ReviewToolbarPreferences.promotingToBar(.redo, in: "")
        let config = ReviewToolbarPreferences.decode(raw)
        #expect(config.barTools.contains(.redo))
        #expect(ReviewToolbarTool.redo.defaultPlacement == .menu)

        let updatedGestures = GesturePreferences.setting(.redo, for: .threeFingerTap, in: "")
        #expect(GesturePreferences.action(for: .threeFingerTap, in: updatedGestures) == .redo)
    }
}
