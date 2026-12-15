//
//  WhiteboardAnnotationStore.swift
//  ReviewFeature
//
//  Created by Amgi Contributors.
//

import AnkiKit
import AppCore
import CoreGraphics
import Foundation
import PencilKit

/// Persists per-card ink inside the active profile directory when
/// `persistPerCard` is enabled.
@MainActor
enum WhiteboardAnnotationStore {
    /// Serial, so a card reopened right after a save reads what was saved.
    private static let queue = DispatchQueue(label: "com.amgiapp.whiteboard-annotations", qos: .utility)

    private static func folderURL() -> URL {
        let profileID = AccountStore.shared.selectedID
        return AccountStore.profileDirectory(for: profileID)
            .appendingPathComponent("whiteboard_annotations", isDirectory: true)
    }

    private static func fileURL(for cardId: CardID) -> URL {
        folderURL().appendingPathComponent("\(cardId.rawValue).pkdrawing")
    }

    /// Written by versions that predate PencilKit. Left in place after
    /// conversion; the new file wins as soon as it exists.
    private static func legacyFileURL(for cardId: CardID) -> URL {
        folderURL().appendingPathComponent("\(cardId.rawValue).json")
    }

    static func load(cardId: CardID) -> (drawing: PKDrawing, canvasWidth: CGFloat)? {
        let url = fileURL(for: cardId)
        let data = queue.sync { try? Data(contentsOf: url) }
        if let data,
           let file = try? PropertyListDecoder().decode(WhiteboardDrawingFile.self, from: data),
           let drawing = try? PKDrawing(data: file.drawing) {
            return (drawing, CGFloat(file.canvasWidth))
        }
        #if canImport(UIKit)
        if let data = try? Data(contentsOf: legacyFileURL(for: cardId)),
           let document = try? JSONDecoder().decode(LegacyWhiteboardDocument.self, from: data),
           !document.strokes.isEmpty {
            return WhiteboardInkConverter.drawing(from: document)
        }
        #endif
        return nil
    }

    static func save(_ drawing: PKDrawing, canvasWidth: CGFloat, for cardId: CardID) {
        let folder = folderURL()
        let url = fileURL(for: cardId)
        let legacyURL = legacyFileURL(for: cardId)
        let isEmpty = drawing.strokes.isEmpty
        let file = WhiteboardDrawingFile(
            canvasWidth: Double(canvasWidth),
            drawing: isEmpty ? Data() : drawing.dataRepresentation()
        )
        queue.async {
            if isEmpty {
                // The user cleared this card, so drop the old format too or
                // the ink would come back on the next visit.
                try? FileManager.default.removeItem(at: url)
                try? FileManager.default.removeItem(at: legacyURL)
                return
            }
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            guard let data = try? encoder.encode(file) else { return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }
}
