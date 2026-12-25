//
//  WhiteboardState.swift
//  ReviewFeature
//
//  Created by Amgi Contributors.
//

import AnkiKit
import AppCore
import CoreGraphics
import Foundation
import Observation
import PencilKit

/// Tool settings, history and per-card ink for the whiteboard.
///
/// The ink itself is deliberately not observed. While the pen is down
/// PencilKit owns it, and nothing in SwiftUI should re-render because a stroke
/// was added; views watch the small flags (`canUndo`, `hasStrokes`) instead.
@Observable
@MainActor
final class WhiteboardState {
    var isOpen: Bool {
        didSet {
            guard !isOpen else { return }
            isMenuOpen = false
            isZoomed = false
        }
    }
    var isInkHidden: Bool = false
    /// Whether the tools are fanned out around the bubble.
    var isMenuOpen: Bool = false

    var selectedTool: WhiteboardTool {
        didSet { defaults.set(selectedTool.rawValue, forKey: WhiteboardPreferences.Keys.selectedTool) }
    }
    var penStyle: WhiteboardInkStyle {
        didSet { defaults.set(penStyle.rawValue, forKey: WhiteboardPreferences.Keys.inkStyle) }
    }
    var strokeWidth: Double {
        didSet { defaults.set(strokeWidth, forKey: WhiteboardPreferences.Keys.strokeWidth) }
    }
    var highlighterWidth: Double {
        didSet { defaults.set(highlighterWidth, forKey: WhiteboardPreferences.Keys.highlighterWidth) }
    }
    var penColorId: String {
        didSet { defaults.set(penColorId, forKey: WhiteboardPreferences.Keys.inkColorId) }
    }
    var highlighterColorId: String {
        didSet { defaults.set(highlighterColorId, forKey: WhiteboardPreferences.Keys.highlighterColorId) }
    }
    var stylusOnly: Bool {
        didSet { defaults.set(stylusOnly, forKey: WhiteboardPreferences.Keys.stylusOnly) }
    }
    var holdToSnapShapes: Bool {
        didSet { defaults.set(holdToSnapShapes, forKey: WhiteboardPreferences.Keys.holdToSnapShapes) }
    }
    var alwaysShowBubble: Bool {
        didSet { defaults.set(alwaysShowBubble, forKey: WhiteboardPreferences.Keys.alwaysShowBubble) }
    }
    var eraserMode: WhiteboardEraserMode {
        didSet { defaults.set(eraserMode.rawValue, forKey: WhiteboardPreferences.Keys.eraserMode) }
    }
    var backgroundMode: WhiteboardBackgroundMode {
        didSet { defaults.set(backgroundMode.rawValue, forKey: WhiteboardPreferences.Keys.backgroundMode) }
    }
    var persistPerCard: Bool {
        didSet {
            defaults.set(persistPerCard, forKey: WhiteboardPreferences.Keys.persistPerCard)
            needsSave = persistPerCard && hasStrokes
            saveNow()
        }
    }

    /// Which screen edge the bubble rests on (0 = left, 1 = right), and how far
    /// down, as a fraction of the card area.
    var bubbleNormalizedX: Double {
        didSet { defaults.set(bubbleNormalizedX, forKey: WhiteboardPreferences.Keys.bubblePositionX) }
    }
    var bubbleNormalizedY: Double {
        didSet { defaults.set(bubbleNormalizedY, forKey: WhiteboardPreferences.Keys.bubblePositionY) }
    }

    // Ink and history. `PKDrawing` is copy-on-write, so snapshots are cheap.
    @ObservationIgnored private(set) var drawing = PKDrawing()
    @ObservationIgnored private var undoHistory: [PKDrawing] = []
    @ObservationIgnored private var redoHistory: [PKDrawing] = []
    private static let maxHistoryDepth = 60

    private(set) var canUndo = false
    private(set) var canRedo = false
    private(set) var hasStrokes = false

    /// Bumped only when the canvas must load `drawing` (undo, redo, clear, new
    /// card), never for strokes that came from the canvas itself.
    private(set) var revision = 0

    /// Width `drawing`'s coordinates are expressed in, and the width of the
    /// canvas on screen (0 until it has been laid out once).
    @ObservationIgnored private var drawingWidth: CGFloat = 0
    @ObservationIgnored private var canvasWidth: CGFloat = 0

    var isZoomed = false
    private(set) var resetZoomRequestID = 0

    @ObservationIgnored private var activeCardId: CardID?
    @ObservationIgnored private var needsSave = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults

    // MARK: - Computed

    var isBubbleVisible: Bool { isOpen || alwaysShowBubble }
    var isCanvasReceivingTouches: Bool { isOpen && selectedTool != .pan && !isInkHidden }
    var isDrawingActive: Bool { isCanvasReceivingTouches }

    /// Matches `WhiteboardBubble`'s resting geometry (52pt circle, 8pt edge
    /// inset) with a small touch cushion so taps on the bubble never trigger
    /// reviewer gestures underneath.
    func isPointInBubble(_ point: CGPoint, containerSize: CGSize) -> Bool {
        guard isBubbleVisible, containerSize.width > 0, containerSize.height > 0 else {
            return false
        }
        let bubbleSize: CGFloat = 52
        let edgeInset: CGFloat = 8
        let inset = bubbleSize * 0.5 + edgeInset
        let isOnLeft = bubbleNormalizedX < 0.5
        let centerX = isOnLeft ? inset : max(inset, containerSize.width - inset)
        let rawY = containerSize.height * CGFloat(bubbleNormalizedY)
        let centerY: CGFloat
        if containerSize.height >= inset * 2 {
            centerY = min(max(rawY, inset), containerSize.height - inset)
        } else {
            centerY = containerSize.height * 0.5
        }
        let hitRadius = bubbleSize * 0.5 + 10
        return hypot(point.x - centerX, point.y - centerY) <= hitRadius
    }

    var inkStyle: WhiteboardInkStyle {
        selectedTool == .highlighter ? .highlighter : penStyle
    }

    var activeColorId: String {
        get { selectedTool == .highlighter ? highlighterColorId : penColorId }
        set {
            if selectedTool == .highlighter {
                highlighterColorId = newValue
            } else {
                penColorId = newValue
            }
        }
    }

    var activeWidth: Double {
        get { selectedTool == .highlighter ? highlighterWidth : strokeWidth }
        set {
            if selectedTool == .highlighter {
                highlighterWidth = newValue
            } else {
                strokeWidth = newValue
            }
        }
    }

    var activeSwatch: WhiteboardInkColor {
        WhiteboardInkColor.resolved(activeColorId, forHighlighter: selectedTool == .highlighter)
    }

    var toolConfiguration: WhiteboardToolConfiguration {
        WhiteboardToolConfiguration(
            tool: selectedTool,
            style: inkStyle,
            colorId: activeColorId,
            width: activeWidth,
            eraserMode: eraserMode
        )
    }

    // MARK: - Init

    init(defaults: UserDefaults = .standard) {
        typealias Keys = WhiteboardPreferences.Keys
        self.defaults = defaults

        func flag(_ key: String, default fallback: Bool) -> Bool {
            defaults.object(forKey: key) == nil ? fallback : defaults.bool(forKey: key)
        }
        func number(_ key: String, default fallback: Double) -> Double {
            defaults.object(forKey: key) == nil ? fallback : defaults.double(forKey: key)
        }
        func choice<Choice: RawRepresentable>(_ key: String, default fallback: Choice) -> Choice
        where Choice.RawValue == String {
            defaults.string(forKey: key).flatMap(Choice.init(rawValue:)) ?? fallback
        }

        isOpen = flag(Keys.enabledByDefault, default: false)
        alwaysShowBubble = flag(Keys.alwaysShowBubble, default: true)

        let storedStyle = choice(Keys.inkStyle, default: WhiteboardInkStyle.fountain)
        penStyle = storedStyle.isHighlighter ? .fountain : storedStyle
        selectedTool = choice(Keys.selectedTool, default: WhiteboardTool.pen)

        strokeWidth = number(Keys.strokeWidth, default: 3)
        highlighterWidth = number(Keys.highlighterWidth, default: 18)
        penColorId = defaults.string(forKey: Keys.inkColorId) ?? WhiteboardInkColor.adaptive.rawValue
        highlighterColorId = defaults.string(forKey: Keys.highlighterColorId)
            ?? WhiteboardInkColor.highlightYellow.rawValue

        stylusOnly = flag(Keys.stylusOnly, default: false)
        holdToSnapShapes = flag(Keys.holdToSnapShapes, default: true)
        eraserMode = choice(Keys.eraserMode, default: WhiteboardEraserMode.stroke)
        backgroundMode = choice(Keys.backgroundMode, default: WhiteboardBackgroundMode.transparent)
        persistPerCard = flag(Keys.persistPerCard, default: false)

        bubbleNormalizedX = number(Keys.bubblePositionX, default: 1) < 0.5 ? 0 : 1
        bubbleNormalizedY = min(max(number(Keys.bubblePositionY, default: 0.5), 0), 1)
    }

    // MARK: - Controls

    func toggleOpen() {
        if isOpen {
            isOpen = false
        } else {
            open()
        }
    }

    /// Opens ready to write: one tap on the bubble and the pen works.
    func open() {
        isOpen = true
        isInkHidden = false
        if selectedTool != .pen && selectedTool != .highlighter {
            selectedTool = .pen
        }
    }

    func selectTool(_ tool: WhiteboardTool) {
        selectedTool = tool
        if tool != .pan { isInkHidden = false }
    }

    func selectStyle(_ style: WhiteboardInkStyle) {
        if style.isHighlighter {
            selectTool(.highlighter)
        } else {
            penStyle = style
            selectTool(.pen)
        }
    }

    func toggleEraser() {
        selectTool(selectedTool == .eraser ? .pen : .eraser)
    }

    func resetZoom() {
        resetZoomRequestID += 1
    }

    // MARK: - Canvas

    /// The canvas reports the ink after the pen, eraser or lasso changed it.
    /// `startsNewStep` is false while one eraser drag is still going, so the
    /// whole drag undoes at once.
    func canvasDidChange(to next: PKDrawing, startsNewStep: Bool) {
        if startsNewStep { recordHistory() }
        drawing = next
        drawingDidChange()
    }

    /// Swaps the stroke just drawn for its snapped shape within the same undo step.
    func replaceWithSnappedShape(_ next: PKDrawing) {
        drawing = next
        drawingDidChange()
    }

    /// Rescales the ink to the canvas's width. Height is ignored on purpose:
    /// it changes whenever the answer buttons appear, and stretching to it
    /// would distort the handwriting. Returns whether the ink changed.
    func canvasWidthDidChange(_ width: CGFloat) -> Bool {
        canvasWidth = width
        let previous = drawingWidth
        drawingWidth = width
        guard previous >= 1, abs(previous - width) > 0.5 else { return false }
        let scale = width / previous
        let transform = CGAffineTransform(scaleX: scale, y: scale)
        drawing = drawing.transformed(using: transform)
        undoHistory = undoHistory.map { $0.transformed(using: transform) }
        redoHistory = redoHistory.map { $0.transformed(using: transform) }
        return true
    }

    // MARK: - History

    func undo() {
        guard let previous = undoHistory.popLast() else { return }
        redoHistory.append(drawing)
        load(previous)
    }

    func redo() {
        guard let next = redoHistory.popLast() else { return }
        undoHistory.append(drawing)
        load(next)
    }

    func clear() {
        guard hasStrokes else { return }
        recordHistory()
        load(PKDrawing())
    }

    private func recordHistory() {
        undoHistory.append(drawing)
        if undoHistory.count > Self.maxHistoryDepth {
            undoHistory.removeFirst(undoHistory.count - Self.maxHistoryDepth)
        }
        redoHistory.removeAll()
    }

    private func load(_ next: PKDrawing) {
        drawing = next
        revision += 1
        drawingDidChange()
    }

    private func drawingDidChange() {
        refreshFlags()
        scheduleSave()
    }

    /// Writes only real changes, so a stroke doesn't invalidate the views
    /// watching these flags.
    private func refreshFlags() {
        let undoable = !undoHistory.isEmpty
        let redoable = !redoHistory.isEmpty
        let inked = !drawing.strokes.isEmpty
        if canUndo != undoable { canUndo = undoable }
        if canRedo != redoable { canRedo = redoable }
        if hasStrokes != inked { hasStrokes = inked }
    }

    // MARK: - Card lifecycle

    func switchToCard(_ cardId: CardID?) {
        guard cardId != activeCardId else { return }
        saveNow()
        activeCardId = cardId
        undoHistory.removeAll()
        redoHistory.removeAll()

        drawing = PKDrawing()
        drawingWidth = canvasWidth
        if persistPerCard, let cardId, let saved = WhiteboardAnnotationStore.load(cardId: cardId) {
            drawing = saved.drawing
            drawingWidth = saved.canvasWidth
            if canvasWidth >= 1 { _ = canvasWidthDidChange(canvasWidth) }
        }
        revision += 1
        refreshFlags()
    }

    private func scheduleSave() {
        guard persistPerCard, activeCardId != nil else { return }
        needsSave = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Writes pending ink immediately: on card change, close and backgrounding.
    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        guard needsSave, persistPerCard, let activeCardId else { return }
        needsSave = false
        WhiteboardAnnotationStore.save(drawing, canvasWidth: drawingWidth, for: activeCardId)
    }
}
