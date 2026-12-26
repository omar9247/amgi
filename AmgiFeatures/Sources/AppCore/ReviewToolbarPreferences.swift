//
//  ReviewToolbarPreferences.swift
//  AppCore
//
//  Created by Amgi Contributors.
//

public import Foundation

/// Where an upper-bar reviewer tool should appear.
public enum ReviewToolbarPlacement: String, CaseIterable, Identifiable, Codable, Sendable {
    case bar
    case menu
    case hidden

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .bar: "Top Bar"
        case .menu: "Overflow Menu"
        case .hidden: "Hidden"
        }
    }

    public var symbolName: String {
        switch self {
        case .bar: "menubar.rectangle"
        case .menu: "ellipsis.circle"
        case .hidden: "eye.slash"
        }
    }
}

/// Customizable tools for the reviewer's upper navigation bar and overflow menu.
public enum ReviewToolbarTool: String, CaseIterable, Identifiable, Codable, Sendable {
    case positionCounter
    case undo
    case redo
    case whiteboard
    case flag
    case mark
    case replayAudio
    case editNote
    case editTemplate
    case lookup
    case suspendCard
    case buryCard
    case reschedule
    case changeDeck
    case forgetCard
    case suspendNote
    case buryNote
    case clearWhiteboard
    case deleteNote

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .positionCounter: "Card Counter"
        case .undo: "Undo"
        case .redo: "Redo"
        case .whiteboard: "Whiteboard"
        case .flag: "Flag"
        case .mark: "Mark Note"
        case .replayAudio: "Replay Audio"
        case .editNote: "Edit Note"
        case .editTemplate: "Edit Template"
        case .lookup: "Look Up"
        case .suspendCard: "Suspend Card"
        case .buryCard: "Bury Card"
        case .reschedule: "Reschedule"
        case .changeDeck: "Change Deck"
        case .forgetCard: "Forget Card"
        case .suspendNote: "Suspend Note"
        case .buryNote: "Bury Note"
        case .clearWhiteboard: "Clear Whiteboard"
        case .deleteNote: "Delete Note"
        }
    }

    public var symbolName: String {
        switch self {
        case .positionCounter: "number"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .whiteboard: "pencil.tip.crop.circle"
        case .flag: "flag"
        case .mark: "star"
        case .replayAudio: "play.circle"
        case .editNote: "pencil"
        case .editTemplate: "square.and.pencil"
        case .lookup: "character.book.closed"
        case .suspendCard: "pause.circle"
        case .buryCard: "moon.zzz"
        case .reschedule: "calendar.badge.clock"
        case .changeDeck: "folder"
        case .forgetCard: "arrow.counterclockwise"
        case .suspendNote: "pause.circle.fill"
        case .buryNote: "moon.zzz.fill"
        case .clearWhiteboard: "eraser"
        case .deleteNote: "trash"
        }
    }

    public var isDestructive: Bool {
        self == .deleteNote
    }

    public var defaultPlacement: ReviewToolbarPlacement {
        switch self {
        case .positionCounter, .undo:
            .bar
        default:
            .menu
        }
    }
}

/// Ordered partition of every `ReviewToolbarTool` across the top bar,
/// overflow (`⋯`) menu, and hidden list.
public struct ReviewToolbarConfig: Codable, Equatable, Sendable {
    public var barTools: [ReviewToolbarTool]
    public var menuTools: [ReviewToolbarTool]
    public var hiddenTools: [ReviewToolbarTool]

    public init(
        barTools: [ReviewToolbarTool],
        menuTools: [ReviewToolbarTool],
        hiddenTools: [ReviewToolbarTool]
    ) {
        self.barTools = barTools
        self.menuTools = menuTools
        self.hiddenTools = hiddenTools
    }

    public static var defaultConfig: ReviewToolbarConfig {
        ReviewToolbarConfig(
            barTools: ReviewToolbarTool.allCases.filter { $0.defaultPlacement == .bar },
            menuTools: ReviewToolbarTool.allCases.filter { $0.defaultPlacement == .menu },
            hiddenTools: []
        )
    }

    /// Deduplicates across buckets and guarantees every `ReviewToolbarTool`
    /// appears exactly once so future additions land safely in the overflow menu.
    public func normalized() -> ReviewToolbarConfig {
        var seen = Set<ReviewToolbarTool>()
        func dedupe(_ list: [ReviewToolbarTool]) -> [ReviewToolbarTool] {
            var out: [ReviewToolbarTool] = []
            for tool in list where seen.insert(tool).inserted {
                out.append(tool)
            }
            return out
        }
        let bar = dedupe(barTools)
        var menu = dedupe(menuTools)
        let hidden = dedupe(hiddenTools)
        for tool in ReviewToolbarTool.allCases where seen.insert(tool).inserted {
            menu.append(tool)
        }
        return ReviewToolbarConfig(barTools: bar, menuTools: menu, hiddenTools: hidden)
    }

    public func placement(of tool: ReviewToolbarTool) -> ReviewToolbarPlacement {
        if barTools.contains(tool) { return .bar }
        if hiddenTools.contains(tool) { return .hidden }
        return .menu
    }

    public mutating func setPlacement(_ placement: ReviewToolbarPlacement, for tool: ReviewToolbarTool) {
        barTools.removeAll { $0 == tool }
        menuTools.removeAll { $0 == tool }
        hiddenTools.removeAll { $0 == tool }
        switch placement {
        case .bar: barTools.append(tool)
        case .menu: menuTools.append(tool)
        case .hidden: hiddenTools.append(tool)
        }
    }

    public mutating func moveBarTool(from index: Int, direction: Int) {
        let target = index + direction
        guard barTools.indices.contains(index), barTools.indices.contains(target) else { return }
        barTools.swapAt(index, target)
    }
}

/// Persistence helpers for upper-bar reviewer toolbar configuration.
public enum ReviewToolbarPreferences {
    public enum Keys {
        public static let configJSON = "review_toolbar_pref_config_json"
        public static let showDeckTitle = "review_toolbar_pref_show_deck_title"
    }

    public static func decode(_ raw: String) -> ReviewToolbarConfig {
        guard !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(ReviewToolbarConfig.self, from: data) else {
            return .defaultConfig
        }
        return decoded.normalized()
    }

    public static func encode(_ config: ReviewToolbarConfig) -> String {
        guard let data = try? JSONEncoder().encode(config.normalized()) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    public static func pinnedCount(in raw: String) -> Int {
        decode(raw).barTools.count
    }

    /// Promotes a tool onto the top bar if it isn't already visible there.
    public static func promotingToBar(_ tool: ReviewToolbarTool, in raw: String) -> String {
        var config = decode(raw)
        if config.placement(of: tool) != .bar {
            config.setPlacement(.bar, for: tool)
        }
        return encode(config)
    }
}
