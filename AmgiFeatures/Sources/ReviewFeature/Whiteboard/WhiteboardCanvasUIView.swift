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
import PencilKit
import QuartzCore
import SwiftUI
import Theme
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The whiteboard's ink surface: PencilKit, Apple's Metal ink engine, over an
/// optional paper background.
struct WhiteboardCanvasView: UIViewRepresentable {
    let state: WhiteboardState
    @Environment(\.colorScheme) private var colorScheme

    func makeUIView(context: Context) -> WhiteboardCanvasUIView {
        WhiteboardCanvasUIView(state: state)
    }

    func updateUIView(_ uiView: WhiteboardCanvasUIView, context: Context) {
        uiView.update(isDarkMode: colorScheme == .dark)
    }
}

/// Exempt in `DesignConformanceTests`: this is a UIKit drawing canvas whose
/// ink/grid fills are drawing state rather than app chrome.
final class WhiteboardCanvasUIView: UIView, PKCanvasViewDelegate, UIPencilInteractionDelegate, UIGestureRecognizerDelegate {
    private let state: WhiteboardState
    private let paperView = WhiteboardPaperView()
    private let canvas = WhiteboardInkCanvas()
    private let holdObserver = PenHoldObserver()
    private let feedbackGenerator = UISelectionFeedbackGenerator()

    private var laidOutSize: CGSize = .zero
    private var loadedRevision: Int?
    private var handledZoomReset: Int
    private var appliedTool: WhiteboardToolConfiguration?

    private var isLoadingDrawing = false
    private var didRecordEraserStep = false

    init(state: WhiteboardState) {
        self.state = state
        self.handledZoomReset = state.resetZoomRequestID
        super.init(frame: .zero)
        backgroundColor = .clear
        clipsToBounds = true

        // Behind the canvas, following its scroll and zoom.
        paperView.backgroundColor = .clear
        paperView.isOpaque = false
        paperView.contentMode = .redraw
        paperView.isUserInteractionEnabled = false
        paperView.layer.anchorPoint = .zero
        addSubview(paperView)

        canvas.delegate = self
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        canvas.bouncesZoom = false
        canvas.minimumZoomScale = 1
        canvas.maximumZoomScale = 1
        addSubview(canvas)

        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = self
        canvas.addInteraction(pencilInteraction)

        addPassiveGesture(holdObserver)
        addFingerTap(fingers: 2, action: #selector(handleUndoTap))
        addFingerTap(fingers: 3, action: #selector(handleRedoTap))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func addPassiveGesture(_ recognizer: UIGestureRecognizer) {
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = self
        canvas.addGestureRecognizer(recognizer)
    }

    private func addFingerTap(fingers: Int, action: Selector) {
        let tap = UITapGestureRecognizer(target: self, action: action)
        tap.numberOfTouchesRequired = fingers
        tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        addPassiveGesture(tap)
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        guard size.width >= 1, size.height >= 1, size != laidOutSize else { return }
        laidOutSize = size

        canvas.setZoomScale(1, animated: false)
        canvas.frame = bounds
        canvas.contentSize = size
        canvas.contentOffset = .zero
        paperView.bounds = CGRect(origin: .zero, size: size)
        syncPaper()

        // The answer bar changes only the height; the ink is untouched then.
        if state.canvasWidthDidChange(size.width) || loadedRevision == nil {
            loadDrawing()
        }
    }

    private func syncPaper() {
        paperView.transform = CGAffineTransform(scaleX: canvas.zoomScale, y: canvas.zoomScale)
        paperView.center = CGPoint(x: -canvas.contentOffset.x, y: -canvas.contentOffset.y)
    }

    // MARK: - State to canvas

    func update(isDarkMode: Bool) {
        overrideUserInterfaceStyle = isDarkMode ? .dark : .light
        paperView.isDarkMode = isDarkMode
        paperView.backgroundMode = state.backgroundMode
        paperView.isHidden = state.isInkHidden
        canvas.isHidden = state.isInkHidden

        let policy: PKCanvasViewDrawingPolicy = state.stylusOnly ? .pencilOnly : .anyInput
        if canvas.drawingPolicy != policy { canvas.drawingPolicy = policy }

        // Over a card the ink must stay aligned with the text underneath, which
        // doesn't zoom. Only the scratchpad pages can be zoomed.
        let maximumZoom: CGFloat = state.backgroundMode == .transparent ? 1 : 4
        if canvas.maximumZoomScale != maximumZoom {
            canvas.maximumZoomScale = maximumZoom
            if canvas.zoomScale > maximumZoom { canvas.setZoomScale(maximumZoom, animated: false) }
        }
        if handledZoomReset != state.resetZoomRequestID {
            handledZoomReset = state.resetZoomRequestID
            canvas.setZoomScale(1, animated: true)
        }

        let configuration = state.toolConfiguration
        if appliedTool != configuration {
            appliedTool = configuration
            canvas.tool = WhiteboardInkConverter.tool(for: configuration)
            // The lasso's cut/copy/duplicate menu belongs to the first responder.
            if configuration.tool == .lasso {
                canvas.becomeFirstResponder()
            } else if canvas.isFirstResponder {
                canvas.resignFirstResponder()
            }
        }

        // Read unconditionally so SwiftUI keeps tracking it before first layout.
        let revision = state.revision
        if let loadedRevision, loadedRevision != revision {
            loadDrawing()
        }
    }

    private func loadDrawing() {
        loadedRevision = state.revision
        isLoadingDrawing = true
        canvas.drawing = state.drawing
        isLoadingDrawing = false
    }

    // MARK: - Canvas to state

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        didRecordEraserStep = false
        if state.isMenuOpen {
            withAnimation(AmgiMotion.quick) { state.isMenuOpen = false }
        }
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoadingDrawing else { return }
        let next = canvas.drawing
        guard next != state.drawing else { return }

        switch state.selectedTool {
        case .eraser:
            state.canvasDidChange(to: next, startsNewStep: !didRecordEraserStep)
            didRecordEraserStep = true
        case .pen, .highlighter:
            state.canvasDidChange(to: next, startsNewStep: true)
            if state.holdToSnapShapes, holdObserver.endedWithHold {
                // Not from inside PencilKit's own change callback.
                Task { [weak self] in self?.snapLastStroke(of: next) }
            }
        case .lasso, .pan:
            state.canvasDidChange(to: next, startsNewStep: true)
        }
    }

    private func snapLastStroke(of expected: PKDrawing) {
        // Replacing the drawing under a moving pen would end its stroke.
        guard !holdObserver.isTouching, state.drawing == expected else { return }
        var strokes = expected.strokes
        guard let last = strokes.last, let shape = WhiteboardInkConverter.snapped(last) else { return }
        strokes[strokes.count - 1] = shape
        state.replaceWithSnappedShape(PKDrawing(strokes: strokes))
        loadDrawing()
        feedbackGenerator.selectionChanged()
    }

    // MARK: - Zoom

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        syncPaper()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        syncPaper()
        let isZoomed = scrollView.zoomScale > 1.02
        if state.isZoomed != isZoomed { state.isZoomed = isZoomed }
    }

    // MARK: - Pencil and finger shortcuts

    func pencilInteraction(_ interaction: UIPencilInteraction, didTap tap: UIPencilInteraction.Tap) {
        state.toggleEraser()
    }

    @objc private func handleUndoTap() {
        state.undo()
    }

    @objc private func handleRedoTap() {
        state.redo()
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

/// `WhiteboardState` owns undo so that buttons, taps and shape snapping share
/// one history. PencilKit registering its own steps would fight with it.
private final class WhiteboardInkCanvas: PKCanvasView {
    override var undoManager: UndoManager? { nil }
}

/// Watches the pen without ever recognizing, to tell whether it rested before
/// lifting: the "hold to snap" gesture.
private final class PenHoldObserver: UIGestureRecognizer {
    private static let holdDuration: TimeInterval = 0.38
    private static let tolerance: CGFloat = 5

    private(set) var isTouching = false
    private(set) var endedWithHold = false
    private var restingPoint: CGPoint = .zero
    private var restingSince: TimeInterval = 0

    override func reset() {
        super.reset()
        isTouching = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        isTouching = true
        endedWithHold = false
        restingPoint = touch.location(in: view)
        restingSince = touch.timestamp
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        let point = touch.location(in: view)
        if hypot(point.x - restingPoint.x, point.y - restingPoint.y) > Self.tolerance {
            restingPoint = point
            restingSince = touch.timestamp
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        isTouching = false
        endedWithHold = (touches.first?.timestamp ?? 0) - restingSince >= Self.holdDuration
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        isTouching = false
        state = .failed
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
