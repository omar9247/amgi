//
//  WhiteboardInkConverter.swift
//  ReviewFeature
//
//  Created by Amgi Contributors.
//

#if canImport(UIKit)
import AppCore
import CoreGraphics
import Foundation
import PencilKit
import UIKit

/// Maps the whiteboard's pens onto PencilKit inks, and turns recognized shapes
/// and pre-PencilKit annotations into PencilKit strokes.
@MainActor
enum WhiteboardInkConverter {
    /// Text has to stay readable under the highlighter, and the canvas is
    /// transparent over the card, so translucency comes from the color.
    private static let highlighterAlpha: CGFloat = 0.35

    static func inkType(for style: WhiteboardInkStyle) -> PKInkingTool.InkType {
        switch style {
        case .fountain: .fountainPen
        case .ballpoint: .monoline
        case .brush: .pen
        case .highlighter: .marker
        }
    }

    /// PencilKit takes light-mode colors and adapts them itself in dark mode.
    static func color(_ colorId: String, for style: WhiteboardInkStyle) -> UIColor {
        WhiteboardInkColor.resolved(colorId, forHighlighter: style.isHighlighter)
            .uiColor(isDark: false, alpha: style.isHighlighter ? highlighterAlpha : 1)
    }

    static func tool(for configuration: WhiteboardToolConfiguration) -> any PKTool {
        switch configuration.tool {
        case .eraser:
            switch configuration.eraserMode {
            case .stroke: return PKEraserTool(.vector)
            case .pixel: return PKEraserTool(.fixedWidthBitmap, width: 16)
            }
        case .lasso:
            return PKLassoTool()
        case .pen, .highlighter, .pan:
            let type = inkType(for: configuration.style)
            let range = type.validWidthRange
            let width = min(max(CGFloat(configuration.width), range.lowerBound), range.upperBound)
            return PKInkingTool(type, color: color(configuration.colorId, for: configuration.style), width: width)
        }
    }

    // MARK: - Hold-to-snap shapes

    /// The clean version of a hand-drawn line, circle, triangle or rectangle,
    /// in the same ink; nil when the stroke doesn't resemble one.
    static func snapped(_ stroke: PKStroke) -> PKStroke? {
        guard !stroke.path.isEmpty else { return nil }
        let samples = stroke.path.interpolatedPoints(by: .distance(4)).map { point in
            let location = point.location.applying(stroke.transform)
            return InkSample(
                x: Double(location.x),
                y: Double(location.y),
                timestamp: point.timeOffset,
                force: Double(point.force),
                altitude: Double(point.altitude),
                azimuth: Double(point.azimuth),
                velocity: 0
            )
        }
        guard let result = WhiteboardShapeSnapper.recognizeAndSnap(samples: samples) else { return nil }

        let corners: [CGPoint]
        switch result.kind {
        case .line, .ellipse:
            corners = []
        case .triangle(let vertices):
            corners = vertices
        case .rectangle(let rect):
            corners = [
                CGPoint(x: rect.minX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.maxY),
            ]
        }

        // Keep the width the user actually drew with.
        let template = stroke.path[stroke.path.count / 2]
        var points: [PKStrokePoint] = []
        points.reserveCapacity(result.samples.count + 16)
        for (index, sample) in result.samples.enumerated() {
            let isEnd = index == 0 || index == result.samples.count - 1
            let isCorner = corners.contains { hypot($0.x - sample.point.x, $0.y - sample.point.y) < 0.01 }
            // A stroke path is a cubic B-spline: it only passes through a
            // control point, and only turns sharply there, when it is tripled.
            for _ in 0..<(isEnd || isCorner ? 3 : 1) {
                points.append(PKStrokePoint(
                    location: sample.point,
                    timeOffset: Double(points.count) * 0.004,
                    size: template.size,
                    opacity: template.opacity,
                    force: template.force,
                    azimuth: template.azimuth,
                    altitude: template.altitude
                ))
            }
        }
        return PKStroke(
            ink: stroke.ink,
            path: PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate)
        )
    }

    // MARK: - Pre-PencilKit annotations

    static func drawing(from document: LegacyWhiteboardDocument) -> (drawing: PKDrawing, canvasWidth: CGFloat) {
        let canvasWidth = max(1, document.strokes.first?.canvasWidth ?? 1)
        let strokes = document.strokes.compactMap { legacy -> PKStroke? in
            guard !legacy.samples.isEmpty else { return nil }
            let scale = canvasWidth / max(1, legacy.canvasWidth)
            let width: Double = legacy.baseWidth * scale
            let size = CGSize(width: width, height: width)
            let points = legacy.samples.enumerated().map { index, sample -> PKStrokePoint in
                let x: Double = sample.x * scale
                let y: Double = sample.y * scale
                return PKStrokePoint(
                    location: CGPoint(x: x, y: y),
                    timeOffset: Double(index) * 0.004,
                    size: size,
                    opacity: 1,
                    force: 1,
                    azimuth: CGFloat(sample.azimuth),
                    altitude: CGFloat(sample.altitude)
                )
            }
            return PKStroke(
                ink: PKInk(inkType(for: legacy.style), color: color(legacy.colorId, for: legacy.style)),
                path: PKStrokePath(controlPoints: points, creationDate: .now)
            )
        }
        return (PKDrawing(strokes: strokes), CGFloat(canvasWidth))
    }
}
#endif
