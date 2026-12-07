//
//  WhiteboardCanvasUIView.swift
//  ReviewFeature
//
//  Created by Amgi Contributors.
//

#if canImport(UIKit)
import AppCore
import CoreGraphics
import Foundation
import QuartzCore
import SwiftUI
import UIKit

/// SwiftUI wrapper around the high-frequency 240Hz UIKit ink canvas with
/// hardware-composited live stroke layer, filled Catmull-Rom ribbon ink,
/// Hold-to-Snap shapes, Lasso selection, and 2-finger zoom/pan/undo.
struct WhiteboardCanvasView: UIViewRepresentable {
    let state: WhiteboardState
    @Environment(\.colorScheme) private var colorScheme

    func makeUIView(context: Context) -> WhiteboardCanvasUIView {
        let view = WhiteboardCanvasUIView()
        view.state = state
        return view
    }

    func updateUIView(_ uiView: WhiteboardCanvasUIView, context: Context) {
        uiView.state = state
        uiView.isDarkMode = colorScheme == .dark
        uiView.isDrawingActive = state.isCanvasReceivingTouches
        uiView.isInkHidden = state.isInkHidden
        uiView.stylusOnly = state.stylusOnly
        uiView.holdToSnapShapes = state.holdToSnapShapes
        uiView.backgroundMode = state.backgroundMode
        uiView.syncCommittedStrokes(
            state.strokes,
            revision: state.revision,
            lastAppendedID: state.lastAppendedStrokeID
        )
        uiView.syncSelection(
            selectedIDs: state.selectedStrokeIDs,
            bounds: state.selectionCanvasBounds
        )
        uiView.syncResetZoom(requestID: state.resetZoomRequestID)
    }
}

/// Exempt in `DesignConformanceTests`: this is a UIKit drawing canvas whose
/// ink/grid fills are drawing state rather than app chrome.
final class WhiteboardCanvasUIView: UIView, UIPencilInteractionDelegate, UIGestureRecognizerDelegate {
    weak var state: WhiteboardState?

    var isDarkMode: Bool = false {
        didSet {
            if oldValue != isDarkMode {
                paperView.isDarkMode = isDarkMode
                invalidateBackingImage()
            }
        }
    }
    var isDrawingActive: Bool = true {
        didSet {
            isUserInteractionEnabled = isDrawingActive
            if !isDrawingActive {
                cancelActiveTouchIfNeeded()
            }
        }
    }
    var isInkHidden: Bool = false {
        didSet {
            if oldValue != isInkHidden {
                committedImageView.isHidden = isInkHidden
                liveStrokeLayer.isHidden = isInkHidden
                lassoSelectionLayer.isHidden = isInkHidden
            }
        }
    }
    var stylusOnly: Bool = false
    var holdToSnapShapes: Bool = true
    var backgroundMode: WhiteboardBackgroundMode = .transparent {
        didSet {
            if oldValue != backgroundMode {
                paperView.backgroundMode = backgroundMode
            }
        }
    }

    private let contentContainer = UIView()
    private let paperView = WhiteboardPaperView()
    private let committedImageView = UIImageView()
    private let liveStrokeLayer = CAShapeLayer()
    private let lassoMarqueeLayer = CAShapeLayer()
    private let lassoSelectionLayer = CAShapeLayer()
    private let lassoHandleLayer = CAShapeLayer()

    private var committedStrokes: [InkStroke] = []
    private var lastSyncedRevision: Int = -1
    private var cachedBackingImage: UIImage?
    private var cachedSize: CGSize = .zero

    // Zoom & pan state
    private var zoomScale: CGFloat = 1.0
    private var panOffset: CGPoint = .zero
    private var lastResetZoomRequestID: Int = 0

    // Active stroke state
    private var activeTouch: UITouch?
    private var activeStabilizer: WhiteboardStrokeStabilizer?
    private var activeSamples: [InkSample] = []
    private var predictedTailSamples: [InkSample] = []
    private var isErasingDrag = false
    private var hasPushedEraseCheckpoint = false

    // Hold-to-Snap Shapes state
    private var snapTimer: Timer?
    private var snapAnchorPoint: CGPoint = .zero
    private var activeSnappedResult: WhiteboardShapeSnapper.SnapResult?
    private var snapInitialTouchPoint: CGPoint = .zero
    private lazy var feedbackGenerator = UISelectionFeedbackGenerator()

    // Lasso state
    private enum LassoInteraction {
        case drawingMarquee
        case moving(lastPoint: CGPoint)
        case resizing(anchor: CGPoint, initialDist: CGFloat, initialStrokes: [InkStroke])
    }
    private var lassoInteraction: LassoInteraction?
    private var lassoPoints: [CGPoint] = []
    private var selectedStrokeIDs: Set<UUID> = []
    private var selectionBounds: CGRect = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = true
        isMultipleTouchEnabled = true

        contentContainer.backgroundColor = .clear
        contentContainer.isOpaque = false
        contentContainer.isUserInteractionEnabled = false
        addSubview(contentContainer)

        paperView.backgroundColor = .clear
        paperView.isOpaque = false
        contentContainer.addSubview(paperView)

        committedImageView.backgroundColor = .clear
        committedImageView.isOpaque = false
        committedImageView.contentMode = .scaleToFill
        contentContainer.addSubview(committedImageView)

        liveStrokeLayer.contentsScale = UIScreen.main.scale
        liveStrokeLayer.lineCap = .round
        liveStrokeLayer.lineJoin = .round
        contentContainer.layer.addSublayer(liveStrokeLayer)

        lassoMarqueeLayer.fillColor = UIColor.systemBlue.withAlphaComponent(0.08).cgColor
        lassoMarqueeLayer.strokeColor = UIColor.systemBlue.cgColor
        lassoMarqueeLayer.lineWidth = 1.6
        lassoMarqueeLayer.lineDashPattern = [6, 4]
        lassoMarqueeLayer.lineCap = .round
        contentContainer.layer.addSublayer(lassoMarqueeLayer)

        lassoSelectionLayer.fillColor = UIColor.systemBlue.withAlphaComponent(0.05).cgColor
        lassoSelectionLayer.strokeColor = UIColor.systemBlue.cgColor
        lassoSelectionLayer.lineWidth = 1.5
        lassoSelectionLayer.lineDashPattern = [5, 4]
        contentContainer.layer.addSublayer(lassoSelectionLayer)

        lassoHandleLayer.fillColor = UIColor.systemBlue.cgColor
        lassoHandleLayer.strokeColor = UIColor.white.cgColor
        lassoHandleLayer.lineWidth = 2.0
        contentContainer.layer.addSublayer(lassoHandleLayer)

        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = self
        addInteraction(pencilInteraction)

        setupGestures()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupGestures() {
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.delegate = self
        addGestureRecognizer(pinch)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleTwoFingerPan(_:)))
        pan.minimumNumberOfTouches = 2
        pan.maximumNumberOfTouches = 2
        pan.delegate = self
        addGestureRecognizer(pan)

        let twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerTap))
        twoFingerTap.numberOfTouchesRequired = 2
        twoFingerTap.numberOfTapsRequired = 1
        twoFingerTap.delegate = self
        addGestureRecognizer(twoFingerTap)

        let threeFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleThreeFingerTap))
        threeFingerTap.numberOfTouchesRequired = 3
        threeFingerTap.numberOfTapsRequired = 1
        threeFingerTap.delegate = self
        addGestureRecognizer(threeFingerTap)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        guard size.width >= 1, size.height >= 1 else { return }
        if size != cachedSize {
            contentContainer.bounds = CGRect(origin: .zero, size: size)
            contentContainer.center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            paperView.frame = contentContainer.bounds
            committedImageView.frame = contentContainer.bounds
            liveStrokeLayer.frame = contentContainer.bounds
            lassoMarqueeLayer.frame = contentContainer.bounds
            lassoSelectionLayer.frame = contentContainer.bounds
            lassoHandleLayer.frame = contentContainer.bounds
            applyZoomAndPanTransform()
            invalidateBackingImage()
            state?.updateSelectionBounds(in: size)
        }
    }

    // MARK: - Sync

    func syncCommittedStrokes(_ strokes: [InkStroke], revision: Int, lastAppendedID: UUID?) {
        guard revision != lastSyncedRevision else { return }
        let prevCount = committedStrokes.count
        lastSyncedRevision = revision
        committedStrokes = strokes

        // O(1) incremental append when a single pen stroke was added on top
        if let appendedID = lastAppendedID,
           let appended = strokes.last,
           appended.id == appendedID,
           !appended.style.isHighlighter,
           strokes.count == prevCount + 1,
           let existing = cachedBackingImage,
           cachedSize == bounds.size,
           bounds.size.width >= 1,
           bounds.size.height >= 1 {
            let updated = appendStroke(appended, onto: existing, canvasSize: bounds.size)
            cachedBackingImage = updated
            committedImageView.image = updated
            return
        }

        invalidateBackingImage()
    }

    func syncSelection(selectedIDs: Set<UUID>, bounds selectionRect: CGRect) {
        if selectedStrokeIDs == selectedIDs && selectionBounds == selectionRect { return }
        selectedStrokeIDs = selectedIDs
        selectionBounds = selectionRect
        updateSelectionOverlay()
    }

    func syncResetZoom(requestID: Int) {
        guard requestID != lastResetZoomRequestID else { return }
        lastResetZoomRequestID = requestID
        zoomScale = 1.0
        panOffset = .zero
        UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.88, initialSpringVelocity: 0) {
            self.applyZoomAndPanTransform()
        }
    }

    private func invalidateBackingImage() {
        cachedBackingImage = nil
        rebuildBackingImage()
    }

    private func rebuildBackingImage() {
        let size = bounds.size
        guard size.width >= 1, size.height >= 1 else { return }
        cachedSize = size
        guard !committedStrokes.isEmpty else {
            cachedBackingImage = nil
            committedImageView.image = nil
            return
        }

        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let img = renderer.image { rendererCtx in
            let ctx = rendererCtx.cgContext
            for stroke in committedStrokes where stroke.style.isHighlighter {
                drawCommittedStroke(stroke, in: ctx, canvasSize: size)
            }
            for stroke in committedStrokes where !stroke.style.isHighlighter {
                drawCommittedStroke(stroke, in: ctx, canvasSize: size)
            }
        }
        cachedBackingImage = img
        committedImageView.image = img
    }

    private func appendStroke(_ stroke: InkStroke, onto existing: UIImage, canvasSize: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)
        return renderer.image { rendererCtx in
            existing.draw(at: .zero)
            drawCommittedStroke(stroke, in: rendererCtx.cgContext, canvasSize: canvasSize)
        }
    }

    // MARK: - UIPencilInteractionDelegate

    func pencilInteraction(_ interaction: UIPencilInteraction, didTap tap: UIPencilInteraction.Tap) {
        state?.toggleEraser()
    }

    // MARK: - Zoom / Pan / Multi-finger Tap Gestures

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        switch recognizer.state {
        case .began:
            cancelActiveTouchIfNeeded()
        case .changed:
            let prevZoom = zoomScale
            let nextZoom = max(1.0, min(4.0, prevZoom * recognizer.scale))
            recognizer.scale = 1.0
            let pinchCenter = recognizer.location(in: self)
            let viewCenter = CGPoint(x: bounds.midX, y: bounds.midY)
            let dx = pinchCenter.x - viewCenter.x - panOffset.x
            let dy = pinchCenter.y - viewCenter.y - panOffset.y
            let ratio = nextZoom / max(0.001, prevZoom)
            panOffset.x -= dx * (ratio - 1)
            panOffset.y -= dy * (ratio - 1)
            zoomScale = nextZoom
            clampPanOffset()
            applyZoomAndPanTransform()
            state?.canvasZoomScale = zoomScale
        case .ended, .cancelled:
            if zoomScale <= 1.03 {
                zoomScale = 1.0
                panOffset = .zero
                UIView.animate(withDuration: 0.2) {
                    self.applyZoomAndPanTransform()
                }
            }
            state?.canvasZoomScale = zoomScale
        default:
            break
        }
    }

    @objc private func handleTwoFingerPan(_ recognizer: UIPanGestureRecognizer) {
        guard zoomScale > 1.01 else { return }
        switch recognizer.state {
        case .began:
            cancelActiveTouchIfNeeded()
        case .changed:
            let t = recognizer.translation(in: self)
            recognizer.setTranslation(.zero, in: self)
            panOffset.x += t.x
            panOffset.y += t.y
            clampPanOffset()
            applyZoomAndPanTransform()
        default:
            break
        }
    }

    @objc private func handleTwoFingerTap() {
        state?.undo()
    }

    @objc private func handleThreeFingerTap() {
        state?.redo()
    }

    private func clampPanOffset() {
        guard zoomScale > 1.0 else {
            panOffset = .zero
            return
        }
        let maxX = bounds.width * (zoomScale - 1.0) * 0.5
        let maxY = bounds.height * (zoomScale - 1.0) * 0.5
        panOffset.x = max(-maxX, min(maxX, panOffset.x))
        panOffset.y = max(-maxY, min(maxY, panOffset.y))
    }

    private func applyZoomAndPanTransform() {
        let tx = panOffset.x
        let ty = panOffset.y
        contentContainer.transform = CGAffineTransform(translationX: tx, y: ty)
            .scaledBy(x: zoomScale, y: zoomScale)
    }

    // MARK: - 240Hz Touch Capture + Palm Rejection + Hold-to-Snap + Lasso

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isDrawingActive, let state else { return }
        // Multi-touch belongs to pinch/pan/tap gestures — abort single-touch drawing
        if (event?.allTouches?.count ?? touches.count) > 1 {
            cancelActiveTouchIfNeeded()
            return
        }
        guard activeTouch == nil, let touch = touches.first else { return }
        if stylusOnly && touch.type != .pencil {
            return
        }
        activeTouch = touch
        let loc = touch.location(in: contentContainer)

        switch state.selectedTool {
        case .pan:
            activeTouch = nil
            return

        case .eraser:
            isErasingDrag = true
            hasPushedEraseCheckpoint = false
            state.eraseDuringDrag(at: loc, in: bounds.size, hasPushedCheckpoint: &hasPushedEraseCheckpoint)
            return

        case .lasso:
            beginLassoTouch(at: loc)
            return

        case .pen, .highlighter:
            isErasingDrag = false
            activeSnappedResult = nil
            snapInitialTouchPoint = loc
            snapAnchorPoint = loc
            let stabilizer = WhiteboardStrokeStabilizer(stability: state.stability)
            activeStabilizer = stabilizer
            activeSamples.removeAll(keepingCapacity: true)
            predictedTailSamples.removeAll(keepingCapacity: true)

            let coalesced = event?.coalescedTouches(for: touch) ?? [touch]
            appendSamples(from: coalesced)
            updatePredicted(from: event?.predictedTouches(for: touch) ?? [])
            updateLiveStrokeLayer()
            if holdToSnapShapes {
                scheduleSnapTimer()
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isDrawingActive, let state, let activeTouch, touches.contains(activeTouch) else { return }
        if (event?.allTouches?.count ?? 1) > 1 {
            cancelActiveTouchIfNeeded()
            return
        }
        let loc = activeTouch.location(in: contentContainer)

        if isErasingDrag {
            let coalesced = event?.coalescedTouches(for: activeTouch) ?? [activeTouch]
            for t in coalesced {
                state.eraseDuringDrag(
                    at: t.location(in: contentContainer),
                    in: bounds.size,
                    hasPushedCheckpoint: &hasPushedEraseCheckpoint
                )
            }
            return
        }

        if state.selectedTool == .lasso {
            moveLassoTouch(to: loc)
            return
        }

        // If already snapped to a straight line, drag endpoint interactively!
        if case .line(let start, _) = activeSnappedResult?.kind {
            let baseTime = activeSamples.first?.timestamp ?? activeTouch.timestamp
            let updated = WhiteboardShapeSnapper.lineSamples(from: start, to: loc, baseTime: baseTime, force: 0.5)
            activeSnappedResult = WhiteboardShapeSnapper.SnapResult(kind: .line(start: start, end: loc), samples: updated)
            activeSamples = updated
            predictedTailSamples.removeAll(keepingCapacity: true)
            updateLiveStrokeLayer()
            return
        }

        // If user moved significantly after a closed shape snapped, release snap
        if activeSnappedResult != nil {
            if hypot(loc.x - snapAnchorPoint.x, loc.y - snapAnchorPoint.y) > 16 {
                activeSnappedResult = nil
            } else {
                return
            }
        }

        let coalesced = event?.coalescedTouches(for: activeTouch) ?? [activeTouch]
        appendSamples(from: coalesced)
        updatePredicted(from: event?.predictedTouches(for: activeTouch) ?? [])
        updateLiveStrokeLayer()

        if holdToSnapShapes && hypot(loc.x - snapAnchorPoint.x, loc.y - snapAnchorPoint.y) > 4.5 {
            snapAnchorPoint = loc
            scheduleSnapTimer()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let activeTouch, touches.contains(activeTouch) else { return }
        finishActiveTouch(finalTouch: activeTouch)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let activeTouch, touches.contains(activeTouch) else { return }
        finishActiveTouch(finalTouch: nil)
    }

    private func cancelActiveTouchIfNeeded() {
        snapTimer?.invalidate()
        snapTimer = nil
        activeTouch = nil
        activeStabilizer = nil
        activeSamples.removeAll(keepingCapacity: true)
        predictedTailSamples.removeAll(keepingCapacity: true)
        activeSnappedResult = nil
        isErasingDrag = false
        hasPushedEraseCheckpoint = false
        lassoInteraction = nil
        lassoPoints.removeAll(keepingCapacity: true)
        liveStrokeLayer.path = nil
        lassoMarqueeLayer.path = nil
    }

    // MARK: - Hold-to-Snap Timer

    private func scheduleSnapTimer() {
        snapTimer?.invalidate()
        guard holdToSnapShapes else { return }
        let timer = Timer(
            timeInterval: 0.38,
            target: self,
            selector: #selector(handleSnapTimerFired),
            userInfo: nil,
            repeats: false
        )
        RunLoop.main.add(timer, forMode: .common)
        snapTimer = timer
    }

    @objc private func handleSnapTimerFired() {
        attemptHoldToSnap()
    }

    private func attemptHoldToSnap() {
        guard activeTouch != nil, activeSnappedResult == nil, !activeSamples.isEmpty else { return }
        guard let snapped = WhiteboardShapeSnapper.recognizeAndSnap(samples: activeSamples) else { return }
        activeSnappedResult = snapped
        activeSamples = snapped.samples
        predictedTailSamples.removeAll(keepingCapacity: true)
        feedbackGenerator.selectionChanged()
        updateLiveStrokeLayer()
    }

    // MARK: - Sample Processing

    private func appendSamples(from touches: [UITouch]) {
        guard var stabilizer = activeStabilizer else { return }
        for t in touches {
            let loc = t.location(in: contentContainer)
            let force = t.type == .pencil ? Double(t.force) : (t.maximumPossibleForce > 0 ? Double(t.force / t.maximumPossibleForce) : 0)
            let raw = InkSample(
                x: Double(loc.x),
                y: Double(loc.y),
                timestamp: t.timestamp,
                force: force,
                altitude: Double(t.altitudeAngle),
                azimuth: Double(t.azimuthAngle(in: contentContainer)),
                velocity: 0
            )
            activeSamples.append(stabilizer.process(raw))
        }
        activeStabilizer = stabilizer
    }

    /// Stabilizes predicted touches through a cloned stabilizer so the live tip
    /// extends seamlessly without directional jumps or kinks.
    private func updatePredicted(from touches: [UITouch]) {
        predictedTailSamples.removeAll(keepingCapacity: true)
        guard !touches.isEmpty, var previewStabilizer = activeStabilizer else { return }
        for t in touches {
            let loc = t.location(in: contentContainer)
            let force = t.type == .pencil ? Double(t.force) : 0
            let raw = InkSample(
                x: Double(loc.x),
                y: Double(loc.y),
                timestamp: t.timestamp,
                force: force,
                altitude: Double(t.altitudeAngle),
                azimuth: Double(t.azimuthAngle(in: contentContainer)),
                velocity: activeSamples.last?.velocity ?? 0
            )
            predictedTailSamples.append(previewStabilizer.process(raw))
        }
    }

    private func finishActiveTouch(finalTouch: UITouch?) {
        snapTimer?.invalidate()
        snapTimer = nil

        if isErasingDrag {
            activeTouch = nil
            isErasingDrag = false
            hasPushedEraseCheckpoint = false
            return
        }

        if let lassoMode = lassoInteraction {
            endLassoTouch(mode: lassoMode)
            activeTouch = nil
            return
        }

        defer {
            activeTouch = nil
            activeStabilizer = nil
            activeSamples.removeAll(keepingCapacity: true)
            predictedTailSamples.removeAll(keepingCapacity: true)
            activeSnappedResult = nil
            liveStrokeLayer.path = nil
        }

        guard let state, !activeSamples.isEmpty else { return }

        let isSnapped = activeSnappedResult != nil
        if !isSnapped, let finalTouch, var stabilizer = activeStabilizer {
            let loc = finalTouch.location(in: contentContainer)
            let endRaw = InkSample(
                x: Double(loc.x),
                y: Double(loc.y),
                timestamp: finalTouch.timestamp,
                force: finalTouch.type == .pencil ? Double(finalTouch.force) : 0,
                altitude: Double(finalTouch.altitudeAngle),
                azimuth: Double(finalTouch.azimuthAngle(in: contentContainer)),
                velocity: 0
            )
            activeSamples.append(contentsOf: stabilizer.finalize(toward: endRaw))
        }

        let finalSamples = WhiteboardStrokeStabilizer.postProcess(
            activeSamples,
            stability: state.stability,
            isSnappedShape: isSnapped
        )
        let stroke = InkStroke(
            style: state.inkStyle,
            colorId: state.activeColorId,
            baseWidth: state.activeWidth,
            stability: state.stability,
            samples: finalSamples,
            canvasSize: bounds.size,
            isSnappedShape: isSnapped ? true : nil
        )
        state.commitStroke(stroke)
    }

    // MARK: - Live CAShapeLayer Rendering (120Hz/240Hz Hardware Compositing)

    private func updateLiveStrokeLayer() {
        guard let state, !activeSamples.isEmpty else {
            liveStrokeLayer.path = nil
            return
        }
        let combined = activeSnappedResult != nil ? activeSamples : (activeSamples + predictedTailSamples)
        let previewStroke = InkStroke(
            style: state.inkStyle,
            colorId: state.activeColorId,
            baseWidth: state.activeWidth,
            stability: state.stability,
            samples: combined,
            canvasSize: bounds.size,
            isSnappedShape: activeSnappedResult != nil ? true : nil
        )

        let swatch = WhiteboardInkColor.resolved(previewStroke.colorId, forHighlighter: previewStroke.style.isHighlighter)
        let alpha: CGFloat = previewStroke.style.isHighlighter ? 0.30 : 1.0
        let color = swatch.uiColor(isDark: isDarkMode, alpha: alpha)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if previewStroke.style.isHighlighter {
            liveStrokeLayer.fillColor = nil
            liveStrokeLayer.strokeColor = color.cgColor
            liveStrokeLayer.lineWidth = CGFloat(previewStroke.baseWidth)
            liveStrokeLayer.path = WhiteboardInkGeometry.buildSmoothCenterlinePath(for: previewStroke, in: bounds.size)
        } else {
            liveStrokeLayer.strokeColor = nil
            liveStrokeLayer.fillColor = color.cgColor
            liveStrokeLayer.path = WhiteboardInkGeometry.buildRibbonPath(for: previewStroke, in: bounds.size)
        }
        CATransaction.commit()
    }

    // MARK: - Lasso Selection Interactions

    private func beginLassoTouch(at loc: CGPoint) {
        guard let state else { return }

        if !selectedStrokeIDs.isEmpty && !selectionBounds.isEmpty {
            let handleCenter = CGPoint(x: selectionBounds.maxX, y: selectionBounds.maxY)
            if hypot(loc.x - handleCenter.x, loc.y - handleCenter.y) <= 26 / max(1, zoomScale) {
                state.beginSelectionTransform()
                let anchor = CGPoint(x: selectionBounds.midX, y: selectionBounds.midY)
                let initDist = max(12, hypot(loc.x - anchor.x, loc.y - anchor.y))
                let initial = state.strokes.filter { selectedStrokeIDs.contains($0.id) }
                lassoInteraction = .resizing(anchor: anchor, initialDist: initDist, initialStrokes: initial)
                return
            }

            if selectionBounds.insetBy(dx: -8, dy: -8).contains(loc) {
                state.beginSelectionTransform()
                lassoInteraction = .moving(lastPoint: loc)
                return
            }

            state.clearSelection()
        }

        lassoPoints = [loc]
        lassoInteraction = .drawingMarquee
        updateLassoMarqueeLayer()
    }

    private func moveLassoTouch(to loc: CGPoint) {
        guard let state, let mode = lassoInteraction else { return }
        switch mode {
        case .drawingMarquee:
            if let last = lassoPoints.last, hypot(loc.x - last.x, loc.y - last.y) >= 3.0 {
                lassoPoints.append(loc)
                updateLassoMarqueeLayer()
            }
        case .moving(let lastPoint):
            let delta = CGSize(width: loc.x - lastPoint.x, height: loc.y - lastPoint.y)
            lassoInteraction = .moving(lastPoint: loc)
            state.translateSelection(by: delta, in: bounds.size)
        case .resizing(let anchor, let initialDist, let initialStrokes):
            let currDist = max(12, hypot(loc.x - anchor.x, loc.y - anchor.y))
            let factor = currDist / initialDist
            var updated: [UUID: InkStroke] = [:]
            for original in initialStrokes {
                updated[original.id] = original.scaled(by: factor, around: anchor, in: bounds.size)
            }
            state.applyResizedStrokes(updated, in: bounds.size)
        }
    }

    private func endLassoTouch(mode: LassoInteraction) {
        guard let state else { return }
        switch mode {
        case .drawingMarquee:
            if lassoPoints.count <= 3, let first = lassoPoints.first {
                state.selectStroke(at: first, canvasSize: bounds.size)
            } else {
                state.selectStrokes(in: lassoPoints, canvasSize: bounds.size)
            }
            lassoPoints.removeAll(keepingCapacity: true)
            lassoMarqueeLayer.path = nil
        case .moving, .resizing:
            state.endSelectionTransform()
        }
        lassoInteraction = nil
    }

    private func updateLassoMarqueeLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if lassoPoints.count >= 2 {
            let path = CGMutablePath()
            path.move(to: lassoPoints[0])
            for pt in lassoPoints.dropFirst() {
                path.addLine(to: pt)
            }
            path.closeSubpath()
            lassoMarqueeLayer.path = path
        } else {
            lassoMarqueeLayer.path = nil
        }
        CATransaction.commit()
    }

    private func updateSelectionOverlay() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if selectedStrokeIDs.isEmpty || selectionBounds.isEmpty {
            lassoSelectionLayer.path = nil
            lassoHandleLayer.path = nil
        } else {
            lassoSelectionLayer.path = UIBezierPath(roundedRect: selectionBounds, cornerRadius: 8).cgPath
            let r: CGFloat = 7
            let handleRect = CGRect(
                x: selectionBounds.maxX - r,
                y: selectionBounds.maxY - r,
                width: r * 2,
                height: r * 2
            )
            lassoHandleLayer.path = UIBezierPath(ovalIn: handleRect).cgPath
        }
        CATransaction.commit()
    }

    // MARK: - Committed Stroke Drawing

    private func drawCommittedStroke(_ stroke: InkStroke, in ctx: CGContext, canvasSize: CGSize) {
        let samples = stroke.samples
        guard !samples.isEmpty else { return }

        let swatch = WhiteboardInkColor.resolved(stroke.colorId, forHighlighter: stroke.style.isHighlighter)
        let alpha: CGFloat = stroke.style.isHighlighter ? 0.30 : 1.0
        let color = swatch.uiColor(isDark: isDarkMode, alpha: alpha)

        ctx.saveGState()
        if stroke.style.isHighlighter {
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(CGFloat(stroke.baseWidth))
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addPath(WhiteboardInkGeometry.buildSmoothCenterlinePath(for: stroke, in: canvasSize))
            ctx.strokePath()
        } else {
            ctx.setFillColor(color.cgColor)
            ctx.addPath(WhiteboardInkGeometry.buildRibbonPath(for: stroke, in: canvasSize))
            ctx.fillPath()
        }
        ctx.restoreGState()
    }
}

/// Dedicated paper/grid layer that only redraws on background mode, appearance, or bounds change.
private final class WhiteboardPaperView: UIView {
    var isDarkMode: Bool = false {
        didSet { if oldValue != isDarkMode { setNeedsDisplay() } }
    }
    var backgroundMode: WhiteboardBackgroundMode = .transparent {
        didSet { if oldValue != backgroundMode { setNeedsDisplay() } }
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), backgroundMode != .transparent else { return }
        let size = bounds.size
        let bgColor = isDarkMode
            ? UIColor(white: 0.11, alpha: 0.96)
            : UIColor(white: 0.985, alpha: 0.96)
        ctx.setFillColor(bgColor.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))

        let patternColor = isDarkMode
            ? UIColor(white: 1.0, alpha: 0.13)
            : UIColor(white: 0.0, alpha: 0.11)

        switch backgroundMode {
        case .transparent, .scratchpadBlank:
            break
        case .scratchpadGrid:
            ctx.setFillColor(patternColor.cgColor)
            let step: CGFloat = 24
            var y: CGFloat = step
            while y < size.height {
                var x: CGFloat = step
                while x < size.width {
                    ctx.fillEllipse(in: CGRect(x: x - 1.1, y: y - 1.1, width: 2.2, height: 2.2))
                    x += step
                }
                y += step
            }
        case .scratchpadSquareGrid:
            ctx.setStrokeColor(patternColor.cgColor)
            ctx.setLineWidth(0.75)
            let step: CGFloat = 24
            var x: CGFloat = step
            while x < size.width {
                ctx.move(to: CGPoint(x: x, y: 0))
                ctx.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            var y: CGFloat = step
            while y < size.height {
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
            ctx.strokePath()
        case .scratchpadLined:
            ctx.setStrokeColor(patternColor.cgColor)
            ctx.setLineWidth(1.0)
            let step: CGFloat = 32
            var y: CGFloat = step
            while y < size.height {
                ctx.move(to: CGPoint(x: 16, y: y))
                ctx.addLine(to: CGPoint(x: size.width - 16, y: y))
                y += step
            }
            ctx.strokePath()
        }
    }
}
#endif
