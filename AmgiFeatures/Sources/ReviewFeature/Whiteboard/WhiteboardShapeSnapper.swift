//
//  WhiteboardShapeSnapper.swift
//  ReviewFeature
//
//  Created by Amgi Contributors.
//

import CoreGraphics
import Foundation

/// GoodNotes-style Hold-to-Snap geometric shape recognizer.
/// Recognizes straight lines (with 0°/45°/90° angle snapping), circles/ellipses,
/// triangles, and rectangles/squares when the stylus pauses still at stroke end.
enum WhiteboardShapeSnapper {
    enum ShapeKind: Equatable, Sendable {
        case line(start: CGPoint, end: CGPoint)
        case ellipse(rect: CGRect)
        case triangle(vertices: [CGPoint])
        case rectangle(rect: CGRect)
    }

    struct SnapResult: Sendable {
        var kind: ShapeKind
        var samples: [InkSample]
    }

    static func recognizeAndSnap(samples: [InkSample]) -> SnapResult? {
        guard samples.count >= 6 else { return nil }
        let points = samples.map(\.point)
        guard let box = boundingBox(of: points) else { return nil }
        let diag = hypot(box.width, box.height)
        guard diag >= 24 else { return nil }

        let totalLen = pathLength(points)
        guard totalLen >= 24 else { return nil }

        let start = points[0]
        let end = points[points.count - 1]
        let endGap = hypot(end.x - start.x, end.y - start.y)

        let baseTime = samples.first?.timestamp ?? 0
        let avgForce = samples.map(\.force).reduce(0, +) / Double(samples.count)

        // 1. Straight line (open stroke with low perpendicular deviation)
        if endGap >= totalLen * 0.60 {
            let maxDev = maxPerpendicularDistance(points, from: start, to: end)
            if maxDev <= max(9.0, endGap * 0.085) {
                let snappedEnd = snapLineAngle(start: start, end: end)
                return SnapResult(
                    kind: .line(start: start, end: snappedEnd),
                    samples: lineSamples(from: start, to: snappedEnd, baseTime: baseTime, force: avgForce)
                )
            }
        }

        // 2. Closed shapes (circle/ellipse, triangle, rectangle)
        let isClosed = endGap <= max(44.0, diag * 0.34)
        guard isClosed, box.width >= 16 || box.height >= 16 else { return nil }

        // Check circle / ellipse first via radial fit around center
        let center = CGPoint(x: box.midX, y: box.midY)
        let rx = max(8, box.width * 0.5)
        let ry = max(8, box.height * 0.5)
        var radialErrSum: CGFloat = 0
        for p in points {
            let nx = (p.x - center.x) / rx
            let ny = (p.y - center.y) / ry
            let normR = hypot(nx, ny)
            radialErrSum += abs(normR - 1.0)
        }
        let meanRadialErr = radialErrSum / CGFloat(points.count)

        // Check polygon simplification for Triangle / Rectangle
        let simplified = simplifyClosedPolygon(points, epsilon: max(8.0, diag * 0.085))
        if simplified.count == 3 {
            return SnapResult(
                kind: .triangle(vertices: simplified),
                samples: polygonSamples(vertices: simplified, closed: true, baseTime: baseTime, force: avgForce)
            )
        }
        if simplified.count == 4 && isApproximatelyRectangular(simplified) {
            let rect = squareNormalizedIfClose(box)
            let verts = [
                CGPoint(x: rect.minX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.maxY),
            ]
            return SnapResult(
                kind: .rectangle(rect: rect),
                samples: polygonSamples(vertices: verts, closed: true, baseTime: baseTime, force: avgForce)
            )
        }

        if meanRadialErr <= 0.19 {
            let rect = squareNormalizedIfClose(box)
            return SnapResult(
                kind: .ellipse(rect: rect),
                samples: ellipseSamples(in: rect, baseTime: baseTime, force: avgForce)
            )
        }

        if simplified.count >= 4 && simplified.count <= 6 && isBoxyFill(points: points, in: box) {
            let rect = squareNormalizedIfClose(box)
            let verts = [
                CGPoint(x: rect.minX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.maxY),
            ]
            return SnapResult(
                kind: .rectangle(rect: rect),
                samples: polygonSamples(vertices: verts, closed: true, baseTime: baseTime, force: avgForce)
            )
        }

        return nil
    }

    /// Live interactive adjustment when the user keeps dragging after a line snaps.
    static func lineSamples(from start: CGPoint, to end: CGPoint, baseTime: TimeInterval, force: Double) -> [InkSample] {
        let snappedEnd = snapLineAngle(start: start, end: end)
        let dist = hypot(snappedEnd.x - start.x, snappedEnd.y - start.y)
        let steps = max(2, min(48, Int(ceil(dist / 6.0))))
        var out: [InkSample] = []
        out.reserveCapacity(steps + 1)
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            out.append(InkSample(
                x: Double(start.x + (snappedEnd.x - start.x) * t),
                y: Double(start.y + (snappedEnd.y - start.y) * t),
                timestamp: baseTime + Double(i) * 0.004,
                force: max(0.35, force),
                altitude: 1.0,
                azimuth: 0,
                velocity: 300
            ))
        }
        return out
    }

    private static func snapLineAngle(start: CGPoint, end: CGPoint) -> CGPoint {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let len = hypot(dx, dy)
        guard len > 12 else { return end }
        let angle = atan2(dy, dx)
        let step = CGFloat.pi / 4.0 // 45° increments (0, 45, 90, 135, 180...)
        let nearest = (angle / step).rounded() * step
        if abs(angle - nearest) <= (6.0 * .pi / 180.0) {
            return CGPoint(x: start.x + cos(nearest) * len, y: start.y + sin(nearest) * len)
        }
        return end
    }

    private static func ellipseSamples(in rect: CGRect, baseTime: TimeInterval, force: Double) -> [InkSample] {
        let cx = rect.midX
        let cy = rect.midY
        let rx = rect.width * 0.5
        let ry = rect.height * 0.5
        let steps = 72
        var out: [InkSample] = []
        out.reserveCapacity(steps + 1)
        for i in 0...steps {
            let theta = (CGFloat(i) / CGFloat(steps)) * .pi * 2.0
            out.append(InkSample(
                x: Double(cx + cos(theta) * rx),
                y: Double(cy + sin(theta) * ry),
                timestamp: baseTime + Double(i) * 0.003,
                force: max(0.35, force),
                altitude: 1.0,
                azimuth: 0,
                velocity: 300
            ))
        }
        return out
    }

    private static func polygonSamples(
        vertices: [CGPoint],
        closed: Bool,
        baseTime: TimeInterval,
        force: Double
    ) -> [InkSample] {
        guard vertices.count >= 2 else { return [] }
        var out: [InkSample] = []
        let edges = closed ? vertices.count : vertices.count - 1
        var idx = 0
        for e in 0..<edges {
            let a = vertices[e]
            let b = vertices[(e + 1) % vertices.count]
            let dist = hypot(b.x - a.x, b.y - a.y)
            let steps = max(2, min(24, Int(ceil(dist / 8.0))))
            for s in 0..<steps {
                let t = CGFloat(s) / CGFloat(steps)
                out.append(InkSample(
                    x: Double(a.x + (b.x - a.x) * t),
                    y: Double(a.y + (b.y - a.y) * t),
                    timestamp: baseTime + Double(idx) * 0.003,
                    force: max(0.35, force),
                    altitude: 1.0,
                    azimuth: 0,
                    velocity: 300
                ))
                idx += 1
            }
        }
        if let first = out.first, closed {
            var closing = first
            closing.timestamp = baseTime + Double(idx) * 0.003
            out.append(closing)
        } else if let last = vertices.last {
            out.append(InkSample(
                x: Double(last.x), y: Double(last.y),
                timestamp: baseTime + Double(idx) * 0.003,
                force: max(0.35, force), altitude: 1.0, azimuth: 0, velocity: 300
            ))
        }
        return out
    }

    private static func squareNormalizedIfClose(_ rect: CGRect) -> CGRect {
        let maxDim = max(rect.width, rect.height)
        guard maxDim > 0 else { return rect }
        if abs(rect.width - rect.height) / maxDim <= 0.14 {
            let side = (rect.width + rect.height) * 0.5
            return CGRect(x: rect.midX - side * 0.5, y: rect.midY - side * 0.5, width: side, height: side)
        }
        return rect
    }

    private static func simplifyClosedPolygon(_ points: [CGPoint], epsilon: CGFloat) -> [CGPoint] {
        guard points.count >= 6 else { return points }
        // Split at farthest point from start, simplify both halves, merge corners
        let start = points[0]
        var farIdx = points.count / 2
        var farDist: CGFloat = 0
        for i in 1..<points.count {
            let d = hypot(points[i].x - start.x, points[i].y - start.y)
            if d > farDist {
                farDist = d
                farIdx = i
            }
        }
        let left = rdp(Array(points[0...farIdx]), epsilon: epsilon)
        let right = rdp(Array(points[farIdx..<points.count]) + [start], epsilon: epsilon)
        var merged = Array(left.dropLast()) + Array(right.dropLast())
        // Merge near-duplicate or collinear closing vertices
        if merged.count >= 4,
           let first = merged.first, let last = merged.last,
           hypot(first.x - last.x, first.y - last.y) < epsilon {
            merged.removeLast()
        }
        return Array(merged)
    }

    private static func rdp(_ pts: [CGPoint], epsilon: CGFloat) -> [CGPoint] {
        guard pts.count >= 3 else { return pts }
        let start = pts[0]
        let end = pts[pts.count - 1]
        var maxDist: CGFloat = 0
        var maxIdx = 0
        for i in 1..<(pts.count - 1) {
            let d = perpendicularDistance(pts[i], from: start, to: end)
            if d > maxDist {
                maxDist = d
                maxIdx = i
            }
        }
        if maxDist > epsilon {
            let left = rdp(Array(pts[0...maxIdx]), epsilon: epsilon)
            let right = rdp(Array(pts[maxIdx..<pts.count]), epsilon: epsilon)
            return Array(left.dropLast()) + right
        }
        return [start, end]
    }

    private static func isApproximatelyRectangular(_ v: [CGPoint]) -> Bool {
        guard v.count == 4 else { return false }
        for i in 0..<4 {
            let a = v[(i + 3) % 4]
            let b = v[i]
            let c = v[(i + 1) % 4]
            let v1 = CGVector(dx: a.x - b.x, dy: a.y - b.y)
            let v2 = CGVector(dx: c.x - b.x, dy: c.y - b.y)
            let l1 = hypot(v1.dx, v1.dy)
            let l2 = hypot(v2.dx, v2.dy)
            guard l1 > 8, l2 > 8 else { return false }
            let cosA = abs((v1.dx * v2.dx + v1.dy * v2.dy) / (l1 * l2))
            if cosA > 0.42 { return false } // > ~25 deg off 90°
        }
        return true
    }

    private static func isBoxyFill(points: [CGPoint], in box: CGRect) -> Bool {
        guard box.width > 12, box.height > 12 else { return false }
        let edgeMargin = max(8.0, min(box.width, box.height) * 0.20)
        var nearBoundary = 0
        for p in points {
            let dx = min(abs(p.x - box.minX), abs(p.x - box.maxX))
            let dy = min(abs(p.y - box.minY), abs(p.y - box.maxY))
            if min(dx, dy) <= edgeMargin {
                nearBoundary += 1
            }
        }
        return Double(nearBoundary) / Double(points.count) >= 0.78
    }

    private static func boundingBox(of pts: [CGPoint]) -> CGRect? {
        guard let first = pts.first else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in pts.dropFirst() {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private static func pathLength(_ pts: [CGPoint]) -> CGFloat {
        guard pts.count >= 2 else { return 0 }
        var len: CGFloat = 0
        for i in 1..<pts.count {
            len += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y)
        }
        return len
    }

    private static func maxPerpendicularDistance(_ pts: [CGPoint], from a: CGPoint, to b: CGPoint) -> CGFloat {
        pts.reduce(0) { max($0, perpendicularDistance($1, from: a, to: b)) }
    }

    private static func perpendicularDistance(_ p: CGPoint, from a: CGPoint, to b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let len = hypot(dx, dy)
        guard len > 0.001 else { return hypot(p.x - a.x, p.y - a.y) }
        return abs(dy * p.x - dx * p.y + b.x * a.y - b.y * a.x) / len
    }
}
