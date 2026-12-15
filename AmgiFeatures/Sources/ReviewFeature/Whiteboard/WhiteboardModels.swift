//
//  WhiteboardModels.swift
//  ReviewFeature
//
//  Created by Amgi Contributors.
//

import AppCore
import CoreGraphics
import Foundation

/// One sampled pen position. Used by the shape recognizer, and to read
/// annotations saved before the whiteboard moved to PencilKit.
struct InkSample: Codable, Equatable, Sendable {
    var x: Double
    var y: Double
    var timestamp: TimeInterval
    var force: Double
    var altitude: Double
    var azimuth: Double
    var velocity: Double

    var point: CGPoint {
        CGPoint(x: x, y: y)
    }
}

/// On-disk stroke format used before PencilKit. Decode only: new annotations
/// are stored as `WhiteboardDrawingFile`.
struct LegacyInkStroke: Codable, Sendable {
    var style: WhiteboardInkStyle
    var colorId: String
    var baseWidth: Double
    var samples: [InkSample]
    var canvasWidth: Double
}

struct LegacyWhiteboardDocument: Codable, Sendable {
    var strokes: [LegacyInkStroke]
}

/// A card's saved ink: PencilKit's own data plus the canvas width it was
/// written at, so it can be rescaled on a different screen or split view.
struct WhiteboardDrawingFile: Codable, Sendable {
    var canvasWidth: Double
    var drawing: Data
}

/// Everything the canvas needs to build its PencilKit tool. Equatable so the
/// tool is only reassigned when something actually changed, because assigning
/// it in the middle of a stroke ends that stroke.
struct WhiteboardToolConfiguration: Equatable {
    var tool: WhiteboardTool
    var style: WhiteboardInkStyle
    var colorId: String
    var width: Double
    var eraserMode: WhiteboardEraserMode
}
