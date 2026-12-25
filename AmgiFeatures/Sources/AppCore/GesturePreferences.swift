//
//  GesturePreferences.swift
//  AppCore
//
//  Created by Amgi Contributors.
//

public import Foundation

/// Touch gestures available during review, modeled after AnkiDroid's
/// gesture controls (3×3 tap zones, directional swipes, and multi-touch).
public enum ReviewGestureTrigger: String, CaseIterable, Identifiable, Codable, Sendable {
    // 3×3 Tap Zones
    case tapTopLeft
    case tapTopCenter
    case tapTopRight
    case tapCenterLeft
    case tapCenter
    case tapCenterRight
    case tapBottomLeft
    case tapBottomCenter
    case tapBottomRight

    // Directional Swipes
    case swipeUp
    case swipeDown
    case swipeLeft
    case swipeRight

    // Multi-touch & Special
    case doubleTap
    case longPress
    case twoFingerTap
    case threeFingerTap

    public var id: String { rawValue }

    public static let tapZones: [ReviewGestureTrigger] = [
        .tapTopLeft, .tapTopCenter, .tapTopRight,
        .tapCenterLeft, .tapCenter, .tapCenterRight,
        .tapBottomLeft, .tapBottomCenter, .tapBottomRight,
    ]

    public static let swipes: [ReviewGestureTrigger] = [
        .swipeUp, .swipeDown, .swipeLeft, .swipeRight,
    ]

    public static let special: [ReviewGestureTrigger] = [
        .doubleTap, .longPress, .twoFingerTap, .threeFingerTap,
    ]

    public var isTapZone: Bool {
        switch self {
        case .tapTopLeft, .tapTopCenter, .tapTopRight,
             .tapCenterLeft, .tapCenter, .tapCenterRight,
             .tapBottomLeft, .tapBottomCenter, .tapBottomRight:
            true
        default:
            false
        }
    }

    public var isSwipe: Bool {
        switch self {
        case .swipeUp, .swipeDown, .swipeLeft, .swipeRight:
            true
        default:
            false
        }
    }

    public var displayName: String {
        switch self {
        case .tapTopLeft: "Top Left"
        case .tapTopCenter: "Top Center"
        case .tapTopRight: "Top Right"
        case .tapCenterLeft: "Center Left"
        case .tapCenter: "Center"
        case .tapCenterRight: "Center Right"
        case .tapBottomLeft: "Bottom Left"
        case .tapBottomCenter: "Bottom Center"
        case .tapBottomRight: "Bottom Right"
        case .swipeUp: "Swipe Up"
        case .swipeDown: "Swipe Down"
        case .swipeLeft: "Swipe Left"
        case .swipeRight: "Swipe Right"
        case .doubleTap: "Double Tap"
        case .longPress: "Long Press"
        case .twoFingerTap: "Two-Finger Tap"
        case .threeFingerTap: "Three-Finger Tap"
        }
    }

    public var shortName: String {
        switch self {
        case .tapTopLeft: "Top L"
        case .tapTopCenter: "Top"
        case .tapTopRight: "Top R"
        case .tapCenterLeft: "Left"
        case .tapCenter: "Center"
        case .tapCenterRight: "Right"
        case .tapBottomLeft: "Bot L"
        case .tapBottomCenter: "Bottom"
        case .tapBottomRight: "Bot R"
        case .swipeUp: "Up"
        case .swipeDown: "Down"
        case .swipeLeft: "Left"
        case .swipeRight: "Right"
        case .doubleTap: "2× Tap"
        case .longPress: "Hold"
        case .twoFingerTap: "2-Finger"
        case .threeFingerTap: "3-Finger"
        }
    }

    public var symbolName: String {
        switch self {
        case .tapTopLeft: "arrow.up.left.square"
        case .tapTopCenter: "arrow.up.square"
        case .tapTopRight: "arrow.up.right.square"
        case .tapCenterLeft: "arrow.left.square"
        case .tapCenter: "hand.tap"
        case .tapCenterRight: "arrow.right.square"
        case .tapBottomLeft: "arrow.down.left.square"
        case .tapBottomCenter: "arrow.down.square"
        case .tapBottomRight: "arrow.down.right.square"
        case .swipeUp: "arrow.up"
        case .swipeDown: "arrow.down"
        case .swipeLeft: "arrow.left"
        case .swipeRight: "arrow.right"
        case .doubleTap: "hand.tap.fill"
        case .longPress: "hand.point.down.fill"
        case .twoFingerTap: "hand.raised.fingers.spread"
        case .threeFingerTap: "hand.raised"
        }
    }

    /// Sensible AnkiDroid-inspired defaults. Single-tap zones and long press
    /// stay off by default so tap-to-lookup, links, audio replay, and text
    /// selection continue working until the user explicitly binds them.
    public var defaultAction: ReviewShortcutAction {
        switch self {
        case .swipeUp: .showAnswerOrGood
        case .swipeDown: .undo
        case .swipeLeft: .answerAgain
        case .swipeRight: .answerGood
        case .doubleTap: .replayAudio
        case .twoFingerTap: .undo
        case .threeFingerTap: .toggleWhiteboard
        case .longPress,
             .tapTopLeft, .tapTopCenter, .tapTopRight,
             .tapCenterLeft, .tapCenter, .tapCenterRight,
             .tapBottomLeft, .tapBottomCenter, .tapBottomRight:
            .none
        }
    }
}

/// Pure persistence helpers for reviewer touch gesture bindings. Stored as a
/// single JSON `[String: String]` payload inside `@Shared(.appStorage(...))`
/// so all views stay reactive across tabs and full-screen covers.
public enum GesturePreferences {
    public enum Keys {
        public static let enabled = "gestures_pref_enabled"
        public static let hapticsEnabled = "gestures_pref_haptics_enabled"
        public static let preferScrollOverVerticalSwipes = "gestures_pref_prefer_scroll_over_vertical_swipes"
        public static let bindingsJSON = "gestures_pref_bindings_json"
    }

    public static func defaultBindings() -> [ReviewGestureTrigger: ReviewShortcutAction] {
        var result: [ReviewGestureTrigger: ReviewShortcutAction] = [:]
        for trigger in ReviewGestureTrigger.allCases {
            result[trigger] = trigger.defaultAction
        }
        return result
    }

    public static func decodeBindings(_ raw: String) -> [ReviewGestureTrigger: ReviewShortcutAction] {
        var bindings = defaultBindings()
        guard !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            return bindings
        }
        for (key, value) in dict {
            if let trigger = ReviewGestureTrigger(rawValue: key),
               let action = ReviewShortcutAction(rawValue: value) {
                bindings[trigger] = action
            }
        }
        return bindings
    }

    public static func encodeBindings(_ bindings: [ReviewGestureTrigger: ReviewShortcutAction]) -> String {
        var plain: [String: String] = [:]
        for (trigger, action) in bindings {
            plain[trigger.rawValue] = action.rawValue
        }
        guard let data = try? JSONEncoder().encode(plain) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    public static func action(for trigger: ReviewGestureTrigger, in raw: String) -> ReviewShortcutAction {
        decodeBindings(raw)[trigger] ?? trigger.defaultAction
    }

    public static func setting(
        _ action: ReviewShortcutAction,
        for trigger: ReviewGestureTrigger,
        in raw: String
    ) -> String {
        var bindings = decodeBindings(raw)
        bindings[trigger] = action
        return encodeBindings(bindings)
    }

    public static func activeCount(in raw: String) -> Int {
        decodeBindings(raw).values.filter { $0 != .none }.count
    }

    /// Maps normalized coordinates in `[0, 1] × [0, 1]` to a 3×3 tap zone.
    public static func zone(for normalizedX: Double, normalizedY: Double) -> ReviewGestureTrigger {
        let clampedX = min(max(normalizedX, 0), 1)
        let clampedY = min(max(normalizedY, 0), 1)
        let col = clampedX < (1.0 / 3.0) ? 0 : (clampedX < (2.0 / 3.0) ? 1 : 2)
        let row = clampedY < (1.0 / 3.0) ? 0 : (clampedY < (2.0 / 3.0) ? 1 : 2)
        switch (row, col) {
        case (0, 0): return .tapTopLeft
        case (0, 1): return .tapTopCenter
        case (0, 2): return .tapTopRight
        case (1, 0): return .tapCenterLeft
        case (1, 1): return .tapCenter
        case (1, 2): return .tapCenterRight
        case (2, 0): return .tapBottomLeft
        case (2, 1): return .tapBottomCenter
        default:     return .tapBottomRight
        }
    }
}
