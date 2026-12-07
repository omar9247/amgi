//
//  WhiteboardModels.swift
//  ReviewFeature
//
//  Created by Amgi Contributors.
//

import AppCore
import CoreGraphics
import Foundation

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

struct InkStroke: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var style: WhiteboardInkStyle
    var colorId: String
    var baseWidth: Double
    var stability: Double
    var samples: [InkSample]
    var canvasWidth: Double
    var canvasHeight: Double
    /// Optional so annotations saved prior to Hold-to-Snap still decode cleanly.
    var isSnappedShape: Bool?

    init(
        id: UUID = UUID(),
        style: WhiteboardInkStyle,
        colorId: String,
        baseWidth: Double,
        stability: Double,
        samples: [InkSample],
        canvasSize: CGSize,
        isSnappedShape: Bool? = nil
    ) {
        self.id = id
        self.style = style
        self.colorId = colorId
        self.baseWidth = baseWidth
        self.stability = stability
        self.samples = samples
        self.canvasWidth = max(1, Double(canvasSize.width))
        self.canvasHeight = max(1, Double(canvasSize.height))
        self.isSnappedShape = isSnappedShape
    }

    var snappedShape: Bool { isSnappedShape ?? false }

    /// Scales a sample from its recorded canvas coordinates into `targetSize`
    /// so annotations survive split-view resizing or device rotation cleanly.
    func scaledPoint(for sample: InkSample, in targetSize: CGSize) -> CGPoint {
        let sx = targetSize.width / max(1, CGFloat(canvasWidth))
        let sy = targetSize.height / max(1, CGFloat(canvasHeight))
        return CGPoint(x: CGFloat(sample.x) * sx, y: CGFloat(sample.y) * sy)
    }

    func boundingBox(in targetSize: CGSize) -> CGRect {
        guard let first = samples.first else { return .zero }
        var minX = scaledPoint(for: first, in: targetSize).x
        var maxX = minX
        var minY = scaledPoint(for: first, in: targetSize).y
        var maxY = minY
        for sample in samples.dropFirst() {
            let pt = scaledPoint(for: sample, in: targetSize)
            minX = min(minX, pt.x)
            maxX = max(maxX, pt.x)
            minY = min(minY, pt.y)
            maxY = max(maxY, pt.y)
        }
        let pad = max(4, CGFloat(baseWidth) * (style == .brush ? 0.9 : 0.65))
        return CGRect(x: minX - pad, y: minY - pad, width: (maxX - minX) + pad * 2, height: (maxY - minY) + pad * 2)
    }

    func translated(by delta: CGSize, in targetSize: CGSize) -> InkStroke {
        let sx = max(1, CGFloat(canvasWidth)) / max(1, targetSize.width)
        let sy = max(1, CGFloat(canvasHeight)) / max(1, targetSize.height)
        let dx = Double(delta.width * sx)
        let dy = Double(delta.height * sy)
        var copy = self
        copy.samples = samples.map { s in
            var next = s
            next.x += dx
            next.y += dy
            return next
        }
        return copy
    }

    func scaled(by scale: CGFloat, around centerInTarget: CGPoint, in targetSize: CGSize) -> InkStroke {
        let clamped = max(0.25, min(4.0, scale))
        let sx = max(1, CGFloat(canvasWidth)) / max(1, targetSize.width)
        let sy = max(1, CGFloat(canvasHeight)) / max(1, targetSize.height)
        let anchorX = Double(centerInTarget.x * sx)
        let anchorY = Double(centerInTarget.y * sy)
        var copy = self
        copy.baseWidth = max(0.8, baseWidth * Double(clamped))
        copy.samples = samples.map { s in
            var next = s
            next.x = anchorX + (s.x - anchorX) * Double(clamped)
            next.y = anchorY + (s.y - anchorY) * Double(clamped)
            return next
        }
        return copy
    }
}

struct WhiteboardDocument: Codable, Equatable, Sendable {
    var cardId: Int64
    var strokes: [InkStroke]
    var updatedAt: Date
}
