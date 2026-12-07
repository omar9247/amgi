//
//  WhiteboardStabilizer.swift
//  ReviewFeature
//
//  Created by Amgi Contributors.
//

import AppCore
import CoreGraphics
import Foundation

/// Velocity-adaptive 1€ (One-Euro) low-pass filter for low-latency pen stabilization.
/// Smooths high-frequency hand tremor when drawing slowly while preserving crisp,
/// responsive tracking during fast strokes.
struct OneEuroFilter: Sendable {
    var minCutoff: Double
    var beta: Double
    var dCutoff: Double

    private var prevValue: Double?
    private var prevDerivative: Double = 0
    private var prevTime: TimeInterval?

    init(minCutoff: Double = 1.8, beta: Double = 0.06, dCutoff: Double = 1.0) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.dCutoff = dCutoff
    }

    mutating func filter(value: Double, timestamp: TimeInterval) -> Double {
        guard let prevValue, let prevTime else {
            self.prevValue = value
            self.prevTime = timestamp
            self.prevDerivative = 0
            return value
        }

        let dt = max(1.0 / 240.0, min(0.05, timestamp - prevTime))
        let rawDerivative = (value - prevValue) / dt
        let alphaD = smoothingFactor(dt: dt, cutoff: dCutoff)
        let smoothedDerivative = exponentialSmooth(alpha: alphaD, current: rawDerivative, previous: prevDerivative)

        let cutoff = minCutoff + beta * abs(smoothedDerivative)
        let alpha = smoothingFactor(dt: dt, cutoff: cutoff)
        let result = exponentialSmooth(alpha: alpha, current: value, previous: prevValue)

        self.prevValue = result
        self.prevDerivative = smoothedDerivative
        self.prevTime = timestamp
        return result
    }

    private func smoothingFactor(dt: Double, cutoff: Double) -> Double {
        let r = 2.0 * Double.pi * cutoff * dt
        return r / (r + 1.0)
    }

    private func exponentialSmooth(alpha: Double, current: Double, previous: Double) -> Double {
        alpha * current + (1.0 - alpha) * previous
    }
}

/// GoodNotes-style stroke stabilization pipeline:
/// - `stability == 0`: raw zero-latency pass-through.
/// - `0 < stability <= 1.0`: velocity-adaptive 1€ filtering on position & pressure
///   plus velocity-gated smooth pull when drawing slowly so curves glide smoothly
///   while fast strokes and sharp corners stay responsive and crisp.
struct WhiteboardStrokeStabilizer: Sendable {
    let stability: Double

    private var filterX: OneEuroFilter
    private var filterY: OneEuroFilter
    private var filterForce: OneEuroFilter
    private var pullAnchor: CGPoint?
    private var lastRaw: InkSample?
    private var lastOutput: InkSample?

    init(stability: Double) {
        let clamped = min(max(stability, 0), 1)
        self.stability = clamped

        // Higher beta keeps fast handwriting locked to the stylus tip without lag,
        // while low minCutoff suppresses slow-speed micro-jitter.
        let posMinCutoff = 12.0 - clamped * 10.6     // 12.0 Hz -> 1.4 Hz
        let posBeta = 0.22 - clamped * 0.175         // 0.22 -> 0.045
        let forceMinCutoff = 12.0 - clamped * 9.5    // 12.0 Hz -> 2.5 Hz

        self.filterX = OneEuroFilter(minCutoff: posMinCutoff, beta: posBeta, dCutoff: 1.2)
        self.filterY = OneEuroFilter(minCutoff: posMinCutoff, beta: posBeta, dCutoff: 1.2)
        self.filterForce = OneEuroFilter(minCutoff: forceMinCutoff, beta: 0.015, dCutoff: 1.0)
    }

    mutating func process(_ raw: InkSample) -> InkSample {
        guard stability > 0.001 else {
            let velocity = computeVelocity(from: lastOutput, toX: raw.x, y: raw.y, timestamp: raw.timestamp, fallback: raw.velocity)
            var out = raw
            out.velocity = velocity
            lastRaw = raw
            lastOutput = out
            return out
        }

        // Smooth velocity-gated spring pull for high-stability handwriting (no hard deadzone cliff)
        var targetX = raw.x
        var targetY = raw.y
        if stability > 0.45 {
            let speedHint: Double
            if let prev = lastRaw {
                let dt = max(1.0 / 240.0, raw.timestamp - prev.timestamp)
                speedHint = hypot(raw.x - prev.x, raw.y - prev.y) / dt
            } else {
                speedHint = 0
            }
            if let anchor = pullAnchor {
                let dx = raw.x - Double(anchor.x)
                let dy = raw.y - Double(anchor.y)
                let dist = hypot(dx, dy)
                // Release pull quickly when fast or large displacement so corners stay crisp
                let extraStiffness = (stability - 0.45) / 0.55
                let slowFactor = max(0.0, 1.0 - speedHint / 420.0)
                let blend = max(0.32, 1.0 - extraStiffness * 0.58 * slowFactor + min(0.45, dist / 28.0))
                let nextX = Double(anchor.x) + dx * min(1.0, blend)
                let nextY = Double(anchor.y) + dy * min(1.0, blend)
                pullAnchor = CGPoint(x: nextX, y: nextY)
                targetX = nextX
                targetY = nextY
            } else {
                pullAnchor = CGPoint(x: raw.x, y: raw.y)
            }
        }
        lastRaw = raw

        let sx = filterX.filter(value: targetX, timestamp: raw.timestamp)
        let sy = filterY.filter(value: targetY, timestamp: raw.timestamp)
        let sf = filterForce.filter(value: raw.force, timestamp: raw.timestamp)
        let velocity = computeVelocity(from: lastOutput, toX: sx, y: sy, timestamp: raw.timestamp, fallback: raw.velocity)

        let out = InkSample(
            x: sx,
            y: sy,
            timestamp: raw.timestamp,
            force: sf,
            altitude: raw.altitude,
            azimuth: raw.azimuth,
            velocity: velocity
        )
        lastOutput = out
        return out
    }

    /// Smoothly closes the tiny gap between stabilized output and the physical touch lift.
    mutating func finalize(toward endSample: InkSample) -> [InkSample] {
        guard stability > 0.001, let last = lastOutput else { return [] }
        let dist = hypot(endSample.x - last.x, endSample.y - last.y)
        guard dist > 0.6 else { return [] }
        let steps = min(4, max(1, Int(ceil(dist / 3.5))))
        var tail: [InkSample] = []
        tail.reserveCapacity(steps)
        for i in 1...steps {
            let t = Double(i) / Double(steps)
            tail.append(InkSample(
                x: last.x + (endSample.x - last.x) * t,
                y: last.y + (endSample.y - last.y) * t,
                timestamp: last.timestamp + max(0.001, endSample.timestamp - last.timestamp) * t,
                force: max(0.05, last.force * (1.0 - 0.30 * t)),
                altitude: endSample.altitude,
                azimuth: endSample.azimuth,
                velocity: last.velocity
            ))
        }
        return tail
    }

    /// Corner-preserving post-commit smoothing pass that polishes curved segments
    /// while locking acute/sharp corners (> 48 deg turn) so letters remain razor-sharp.
    static func postProcess(
        _ rawSamples: [InkSample],
        stability: Double,
        isSnappedShape: Bool = false
    ) -> [InkSample] {
        guard !isSnappedShape, rawSamples.count >= 3 else { return rawSamples }

        // 1. Deduplicate near-identical samples so normal vectors remain stable
        var cleaned: [InkSample] = [rawSamples[0]]
        cleaned.reserveCapacity(rawSamples.count)
        for i in 1..<(rawSamples.count - 1) {
            let prev = cleaned[cleaned.count - 1]
            let curr = rawSamples[i]
            if hypot(curr.x - prev.x, curr.y - prev.y) >= 0.75 {
                cleaned.append(curr)
            }
        }
        if let last = rawSamples.last {
            cleaned.append(last)
        }

        guard cleaned.count >= 5, stability > 0.04 else { return cleaned }

        // 2. Corner-preserving weighted Laplacian polish + force/velocity smoothing
        let weight = min(0.28, stability * 0.26)
        var polished = cleaned
        for i in 1..<(cleaned.count - 1) {
            let a = cleaned[i - 1]
            let b = cleaned[i]
            let c = cleaned[i + 1]

            let v1x = b.x - a.x
            let v1y = b.y - a.y
            let v2x = c.x - b.x
            let v2y = c.y - b.y
            let len1 = hypot(v1x, v1y)
            let len2 = hypot(v2x, v2y)

            let isCorner: Bool
            if len1 > 0.5 && len2 > 0.5 {
                let cosTheta = (v1x * v2x + v1y * v2y) / (len1 * len2)
                isCorner = cosTheta < 0.67 // ~48 deg or sharper turn
            } else {
                isCorner = false
            }

            if !isCorner {
                let avgX = 0.5 * (a.x + c.x)
                let avgY = 0.5 * (a.y + c.y)
                polished[i].x = b.x * (1.0 - weight) + avgX * weight
                polished[i].y = b.y * (1.0 - weight) + avgY * weight
            }
            polished[i].force = 0.25 * a.force + 0.5 * b.force + 0.25 * c.force
            polished[i].velocity = 0.25 * a.velocity + 0.5 * b.velocity + 0.25 * c.velocity
        }
        return polished
    }

    private func computeVelocity(
        from prev: InkSample?,
        toX: Double,
        y toY: Double,
        timestamp: TimeInterval,
        fallback: Double
    ) -> Double {
        guard let prev else { return fallback }
        let dt = max(1.0 / 240.0, timestamp - prev.timestamp)
        let inst = hypot(toX - prev.x, toY - prev.y) / dt
        return prev.velocity > 0 ? (0.35 * inst + 0.65 * prev.velocity) : inst
    }
}

/// Shared variable-width Catmull-Rom ribbon builder, arc-length tapering,
/// and hit-test / lasso geometry used by the live UIKit canvas, eraser, and preview.
enum WhiteboardInkGeometry {
    private struct RibbonVertex {
        var point: CGPoint
        var width: CGFloat
    }

    static func strokeWidth(
        arcDistance: CGFloat,
        totalLength: CGFloat,
        sample: InkSample,
        style: WhiteboardInkStyle,
        baseWidth: Double,
        stability: Double,
        isSnappedShape: Bool = false
    ) -> CGFloat {
        let base = max(0.75, CGFloat(baseWidth))
        if isSnappedShape || style == .highlighter {
            return base
        }

        switch style {
        case .ballpoint:
            // Crisp GoodNotes ballpoint: subtle velocity responsiveness with clean round ends
            let speedNorm = min(max(CGFloat(sample.velocity) / 1400.0, 0), 1)
            let modulation = 1.0 - speedNorm * 0.08
            let taper = arcEndTaper(arcDistance: arcDistance, totalLength: totalLength, minScale: 0.72, span: 7)
            return max(0.65, base * modulation * taper)

        case .highlighter:
            return base

        case .fountain:
            // Responsive Apple Pencil pressure + tilt/velocity fallback for finger
            let pressureFactor: CGFloat
            if sample.force > 0.01 {
                let norm = min(max((sample.force - 0.12) / 1.75, 0.0), 1.0)
                let tiltBoost = sample.altitude > 0 && sample.altitude < 1.1 ? (1.1 - sample.altitude) * 0.14 : 0
                pressureFactor = CGFloat(0.45 + norm * 0.95 + tiltBoost)
            } else {
                let speedNorm = min(max(sample.velocity / 1150.0, 0.0), 1.0)
                let variance = 0.50 - 0.20 * stability
                pressureFactor = CGFloat(1.12 - speedNorm * variance)
            }
            let taper = arcEndTaper(arcDistance: arcDistance, totalLength: totalLength, minScale: 0.42, span: 12)
            let damped = 1.0 + (pressureFactor - 1.0) * CGFloat(1.0 - 0.25 * stability)
            return max(0.65, base * damped * taper)

        case .brush:
            let pressureFactor: CGFloat
            if sample.force > 0.01 {
                let norm = min(max((sample.force - 0.08) / 1.55, 0.0), 1.0)
                pressureFactor = CGFloat(0.32 + norm * 1.55)
            } else {
                let speedNorm = min(max(sample.velocity / 950.0, 0.0), 1.0)
                pressureFactor = CGFloat(1.42 - speedNorm * 0.80)
            }
            let taper = arcEndTaper(arcDistance: arcDistance, totalLength: totalLength, minScale: 0.28, span: 14)
            return max(0.65, base * pressureFactor * taper)
        }
    }

    /// Legacy index-based signature retained for the Settings stability strip preview.
    static func strokeWidth(
        at index: Int,
        totalCount: Int,
        sample: InkSample,
        style: WhiteboardInkStyle,
        baseWidth: Double,
        stability: Double
    ) -> CGFloat {
        let totalLen = CGFloat(max(1, totalCount - 1)) * 6.0
        let arcDist = CGFloat(index) * 6.0
        return strokeWidth(
            arcDistance: arcDist,
            totalLength: totalLen,
            sample: sample,
            style: style,
            baseWidth: baseWidth,
            stability: stability
        )
    }

    private static func arcEndTaper(
        arcDistance: CGFloat,
        totalLength: CGFloat,
        minScale: CGFloat,
        span: CGFloat
    ) -> CGFloat {
        guard totalLength > 4 else { return 1.0 }
        let effectiveSpan = min(span, totalLength * 0.25)
        guard effectiveSpan > 0.5 else { return 1.0 }
        let edgeDist = min(arcDistance, max(0, totalLength - arcDistance))
        if edgeDist >= effectiveSpan { return 1.0 }
        let t = edgeDist / effectiveSpan
        // Smoothstep avoids linear sharp slope transitions
        let smoothT = t * t * (3 - 2 * t)
        return minScale + (1.0 - minScale) * smoothT
    }

    /// Builds a single closed smooth filled ribbon `CGPath` for variable-width pens
    /// (`fountain`, `brush`, `ballpoint`). Zero micro-segment notches, crisp edges at any DPI.
    static func buildRibbonPath(for stroke: InkStroke, in canvasSize: CGSize) -> CGPath {
        let samples = stroke.samples
        let path = CGMutablePath()
        guard !samples.isEmpty else { return path }

        if samples.count == 1 {
            let pt = stroke.scaledPoint(for: samples[0], in: canvasSize)
            let r = max(0.5, CGFloat(stroke.baseWidth) * 0.5)
            path.addEllipse(in: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2))
            return path
        }

        // Convert to canvas points & cumulative arc length
        var pts: [CGPoint] = []
        pts.reserveCapacity(samples.count)
        var cumDist: [CGFloat] = [0]
        cumDist.reserveCapacity(samples.count)

        for i in 0..<samples.count {
            let p = stroke.scaledPoint(for: samples[i], in: canvasSize)
            pts.append(p)
            if i > 0 {
                let d = hypot(p.x - pts[i - 1].x, p.y - pts[i - 1].y)
                cumDist.append(cumDist[i - 1] + d)
            }
        }

        let totalLength = cumDist.last ?? 0
        if totalLength < 0.75 {
            let p = pts[0]
            let r = max(0.5, CGFloat(stroke.baseWidth) * 0.5)
            path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            return path
        }

        // Compute target widths at raw samples
        var rawWidths: [CGFloat] = []
        rawWidths.reserveCapacity(samples.count)
        for i in 0..<samples.count {
            rawWidths.append(strokeWidth(
                arcDistance: cumDist[i],
                totalLength: totalLength,
                sample: samples[i],
                style: stroke.style,
                baseWidth: stroke.baseWidth,
                stability: stroke.stability,
                isSnappedShape: stroke.snappedShape
            ))
        }

        // Upsample curves using midpoint quadratic / Catmull-Rom subdivisions
        var vertices: [RibbonVertex] = []
        vertices.reserveCapacity(pts.count * 3)

        if stroke.snappedShape {
            // Snapped shapes keep exact geometric vertices with mild subdivision along curves
            for i in 0..<pts.count {
                vertices.append(RibbonVertex(point: pts[i], width: rawWidths[i]))
            }
        } else {
            vertices.append(RibbonVertex(point: pts[0], width: rawWidths[0]))
            for i in 1..<pts.count {
                let p0 = pts[i - 1]
                let p1 = pts[i]
                let w0 = rawWidths[i - 1]
                let w1 = rawWidths[i]
                let segLen = hypot(p1.x - p0.x, p1.y - p0.y)

                if pts.count >= 3 && i < pts.count - 1 {
                    let prev = i >= 2 ? pts[i - 2] : p0
                    let next = pts[i + 1]
                    let steps = max(1, min(8, Int(ceil(segLen / 3.0))))
                    for s in 1...steps {
                        let t = CGFloat(s) / CGFloat(steps)
                        let pt = catmullRom(p0: prev, p1: p0, p2: p1, p3: next, t: t)
                        let w = w0 + (w1 - w0) * t
                        appendIfDistinct(&vertices, point: pt, width: w)
                    }
                } else {
                    let steps = max(1, min(6, Int(ceil(segLen / 3.5))))
                    for s in 1...steps {
                        let t = CGFloat(s) / CGFloat(steps)
                        let pt = CGPoint(x: p0.x + (p1.x - p0.x) * t, y: p0.y + (p1.y - p0.y) * t)
                        let w = w0 + (w1 - w0) * t
                        appendIfDistinct(&vertices, point: pt, width: w)
                    }
                }
            }
        }

        guard vertices.count >= 2 else {
            let p = pts[0]
            let r = max(0.5, rawWidths[0] * 0.5)
            path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            return path
        }

        // Compute smooth left/right boundary vertices from averaged tangents
        var leftPts: [CGPoint] = []
        var rightPts: [CGPoint] = []
        leftPts.reserveCapacity(vertices.count)
        rightPts.reserveCapacity(vertices.count)

        for i in 0..<vertices.count {
            let prev = i > 0 ? vertices[i - 1].point : vertices[i].point
            let next = i + 1 < vertices.count ? vertices[i + 1].point : vertices[i].point
            var tx = next.x - prev.x
            var ty = next.y - prev.y
            let len = hypot(tx, ty)
            if len > 0.0001 {
                tx /= len
                ty /= len
            } else {
                tx = 1
                ty = 0
            }
            let nx = -ty
            let ny = tx
            let halfW = max(0.3, vertices[i].width * 0.5)
            let c = vertices[i].point
            leftPts.append(CGPoint(x: c.x + nx * halfW, y: c.y + ny * halfW))
            rightPts.append(CGPoint(x: c.x - nx * halfW, y: c.y - ny * halfW))
        }

        // Build closed ribbon path with smooth midpoint curves & round caps
        path.move(to: leftPts[0])
        if leftPts.count > 2 {
            for i in 1..<(leftPts.count - 1) {
                let mid = CGPoint(
                    x: (leftPts[i].x + leftPts[i + 1].x) * 0.5,
                    y: (leftPts[i].y + leftPts[i + 1].y) * 0.5
                )
                path.addQuadCurve(to: mid, control: leftPts[i])
            }
        }
        path.addLine(to: leftPts[leftPts.count - 1])

        // End round cap (outward along end tangent +T, sweeping +N -> +T -> -N)
        let endCenter = vertices[vertices.count - 1].point
        let endR = max(0.3, vertices[vertices.count - 1].width * 0.5)
        let endPrev = vertices[vertices.count - 2].point
        var endTx = endCenter.x - endPrev.x
        var endTy = endCenter.y - endPrev.y
        let endTLen = hypot(endTx, endTy)
        if endTLen > 0.0001 {
            endTx /= endTLen
            endTy /= endTLen
        } else {
            endTx = 1; endTy = 0
        }
        let endNx = -endTy
        let endNy = endTx
        let capSteps = 6
        for s in 1...capSteps {
            let angle = (.pi * 0.5) - (CGFloat(s) / CGFloat(capSteps)) * .pi
            let cosA = cos(angle)
            let sinA = sin(angle)
            let pt = CGPoint(
                x: endCenter.x + (endTx * cosA + endNx * sinA) * endR,
                y: endCenter.y + (endTy * cosA + endNy * sinA) * endR
            )
            path.addLine(to: pt)
        }

        // Walk back along right side
        if rightPts.count > 2 {
            for i in stride(from: rightPts.count - 2, through: 1, by: -1) {
                let mid = CGPoint(
                    x: (rightPts[i].x + rightPts[i - 1].x) * 0.5,
                    y: (rightPts[i].y + rightPts[i - 1].y) * 0.5
                )
                path.addQuadCurve(to: mid, control: rightPts[i])
            }
        }
        path.addLine(to: rightPts[0])

        // Start round cap (outward along -T, sweeping -N -> -T -> +N)
        let startCenter = vertices[0].point
        let startR = max(0.3, vertices[0].width * 0.5)
        let startNext = vertices[1].point
        var startTx = startNext.x - startCenter.x
        var startTy = startNext.y - startCenter.y
        let startTLen = hypot(startTx, startTy)
        if startTLen > 0.0001 {
            startTx /= startTLen
            startTy /= startTLen
        } else {
            startTx = 1; startTy = 0
        }
        let startNx = -startTy
        let startNy = startTx
        for s in 1...capSteps {
            let angle = -(.pi * 0.5) - (CGFloat(s) / CGFloat(capSteps)) * .pi
            let cosA = cos(angle)
            let sinA = sin(angle)
            let pt = CGPoint(
                x: startCenter.x + (startTx * cosA + startNx * sinA) * startR,
                y: startCenter.y + (startTy * cosA + startNy * sinA) * startR
            )
            path.addLine(to: pt)
        }

        path.closeSubpath()
        return path
    }

    /// Builds a smooth single quadratic centerline `CGPath` for uniform-width tools like Highlighter.
    static func buildSmoothCenterlinePath(for stroke: InkStroke, in canvasSize: CGSize) -> CGPath {
        let samples = stroke.samples
        let path = CGMutablePath()
        guard !samples.isEmpty else { return path }

        let p0 = stroke.scaledPoint(for: samples[0], in: canvasSize)
        path.move(to: p0)
        if samples.count == 1 {
            path.addLine(to: CGPoint(x: p0.x + 0.1, y: p0.y + 0.1))
            return path
        }
        if stroke.snappedShape {
            for i in 1..<samples.count {
                path.addLine(to: stroke.scaledPoint(for: samples[i], in: canvasSize))
            }
            return path
        }
        for i in 1..<samples.count {
            let prev = stroke.scaledPoint(for: samples[i - 1], in: canvasSize)
            let curr = stroke.scaledPoint(for: samples[i], in: canvasSize)
            let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
            path.addQuadCurve(to: mid, control: prev)
        }
        path.addLine(to: stroke.scaledPoint(for: samples[samples.count - 1], in: canvasSize))
        return path
    }

    private static func appendIfDistinct(_ vertices: inout [RibbonVertex], point: CGPoint, width: CGFloat) {
        if let last = vertices.last, hypot(point.x - last.point.x, point.y - last.point.y) < 0.4 {
            return
        }
        vertices.append(RibbonVertex(point: point, width: width))
    }

    private static func catmullRom(p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint, t: CGFloat) -> CGPoint {
        let t2 = t * t
        let t3 = t2 * t
        let x = 0.5 * (
            (2 * p1.x) +
            (-p0.x + p2.x) * t +
            (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2 +
            (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * t3
        )
        let y = 0.5 * (
            (2 * p1.y) +
            (-p0.y + p2.y) * t +
            (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2 +
            (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * t3
        )
        return CGPoint(x: x, y: y)
    }

    static func hitTest(
        stroke: InkStroke,
        point: CGPoint,
        in canvasSize: CGSize,
        tolerance: CGFloat = 14
    ) -> Bool {
        let samples = stroke.samples
        guard !samples.isEmpty else { return false }
        let hitRadius = max(tolerance, CGFloat(stroke.baseWidth) * 0.65 + 8)
        if samples.count == 1 {
            let p = stroke.scaledPoint(for: samples[0], in: canvasSize)
            return hypot(p.x - point.x, p.y - point.y) <= hitRadius
        }
        for idx in 1..<samples.count {
            let a = stroke.scaledPoint(for: samples[idx - 1], in: canvasSize)
            let b = stroke.scaledPoint(for: samples[idx], in: canvasSize)
            if distanceFromPoint(point, toSegmentA: a, b: b) <= hitRadius {
                return true
            }
        }
        return false
    }

    static func splitStroke(
        _ stroke: InkStroke,
        erasingAt point: CGPoint,
        radius: CGFloat,
        in canvasSize: CGSize
    ) -> [InkStroke] {
        var keptRuns: [[InkSample]] = []
        var currentRun: [InkSample] = []

        for sample in stroke.samples {
            let pt = stroke.scaledPoint(for: sample, in: canvasSize)
            if hypot(pt.x - point.x, pt.y - point.y) <= radius {
                if !currentRun.isEmpty {
                    keptRuns.append(currentRun)
                    currentRun.removeAll(keepingCapacity: true)
                }
            } else {
                currentRun.append(sample)
            }
        }
        if !currentRun.isEmpty {
            keptRuns.append(currentRun)
        }

        if keptRuns.count == 1, keptRuns[0].count == stroke.samples.count {
            return [stroke]
        }

        return keptRuns.compactMap { run in
            guard !run.isEmpty else { return nil }
            return InkStroke(
                style: stroke.style,
                colorId: stroke.colorId,
                baseWidth: stroke.baseWidth,
                stability: stroke.stability,
                samples: run,
                canvasSize: canvasSize,
                isSnappedShape: stroke.isSnappedShape
            )
        }
    }

    /// Ray-casting polygon containment check for the GoodNotes Lasso tool.
    static func strokeIntersectsLasso(
        _ stroke: InkStroke,
        polygon: [CGPoint],
        in canvasSize: CGSize
    ) -> Bool {
        guard polygon.count >= 3, !stroke.samples.isEmpty else { return false }
        var insideCount = 0
        let total = stroke.samples.count
        for sample in stroke.samples {
            let pt = stroke.scaledPoint(for: sample, in: canvasSize)
            if pointInPolygon(pt, polygon: polygon) {
                insideCount += 1
                if insideCount * 2 >= total || insideCount >= 3 {
                    return true
                }
            }
        }
        return insideCount > 0 && insideCount * 3 >= total
    }

    static func pointInPolygon(_ point: CGPoint, polygon: [CGPoint]) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let pi = polygon[i]
            let pj = polygon[j]
            if ((pi.y > point.y) != (pj.y > point.y)) &&
                (point.x < (pj.x - pi.x) * (point.y - pi.y) / max(0.00001, (pj.y - pi.y)) + pi.x) {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    static func distanceFromPoint(_ p: CGPoint, toSegmentA a: CGPoint, b: CGPoint) -> CGFloat {
        let abx = b.x - a.x
        let aby = b.y - a.y
        let lenSq = abx * abx + aby * aby
        if lenSq <= 0.0001 {
            return hypot(p.x - a.x, p.y - a.y)
        }
        let t = max(0, min(1, ((p.x - a.x) * abx + (p.y - a.y) * aby) / lenSq))
        let projX = a.x + t * abx
        let projY = a.y + t * aby
        return hypot(p.x - projX, p.y - projY)
    }
}
