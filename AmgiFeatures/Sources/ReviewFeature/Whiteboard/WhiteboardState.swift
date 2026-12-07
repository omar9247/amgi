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

@Observable
@MainActor
final class WhiteboardState {
    var isOpen: Bool
    var isInkHidden: Bool = false

    var selectedTool: WhiteboardTool {
        didSet { defaults.set(selectedTool.rawValue, forKey: WhiteboardPreferences.Keys.selectedTool) }
    }

    var penStyle: WhiteboardInkStyle {
        didSet {
            let safe = penStyle.isHighlighter ? .fountain : penStyle
            if safe != penStyle { penStyle = safe; return }
            defaults.set(safe.rawValue, forKey: WhiteboardPreferences.Keys.inkStyle)
        }
    }

    var stability: Double {
        didSet { defaults.set(stability, forKey: WhiteboardPreferences.Keys.stability) }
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
            if persistPerCard, let activeCardId {
                WhiteboardAnnotationStore.save(strokes, for: activeCardId)
            }
        }
    }

    // Floating bubble & expandable GoodNotes bar state
    var isToolbarExpanded: Bool {
        didSet { defaults.set(isToolbarExpanded, forKey: WhiteboardPreferences.Keys.toolbarExpanded) }
    }
    var bubbleNormalizedX: Double {
        didSet { defaults.set(bubbleNormalizedX, forKey: WhiteboardPreferences.Keys.bubblePositionX) }
    }
    var bubbleNormalizedY: Double {
        didSet { defaults.set(bubbleNormalizedY, forKey: WhiteboardPreferences.Keys.bubblePositionY) }
    }

    // Document strokes & full history stack
    var strokes: [InkStroke] = []
    private var undoHistory: [[InkStroke]] = []
    private var redoHistory: [[InkStroke]] = []
    private static let maxHistoryDepth = 60

    private(set) var revision: Int = 0
    private(set) var lastAppendedStrokeID: UUID?
    private(set) var activeCardId: CardID?

    // Lasso selection
    var selectedStrokeIDs: Set<UUID> = []
    var selectionCanvasBounds: CGRect = .zero

    // Canvas zoom tracking
    var canvasZoomScale: CGFloat = 1.0
    private(set) var resetZoomRequestID: Int = 0

    @ObservationIgnored private let defaults: UserDefaults

    // MARK: - Computed

    var isOverlayVisible: Bool { isOpen || alwaysShowBubble }
    var isCanvasReceivingTouches: Bool { isOpen && selectedTool != .pan }
    var isDrawingActive: Bool {
        get { isOpen && selectedTool != .pan }
        set {
            if newValue {
                if selectedTool == .pan { selectedTool = .pen }
            } else {
                selectedTool = .pan
            }
        }
    }

    var isEraserSelected: Bool {
        get { selectedTool == .eraser }
        set { selectedTool = newValue ? .eraser : .pen }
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

    var penSwatch: WhiteboardInkColor {
        WhiteboardInkColor.resolved(penColorId, forHighlighter: false)
    }

    var highlighterSwatch: WhiteboardInkColor {
        WhiteboardInkColor.resolved(highlighterColorId, forHighlighter: true)
    }

    var canUndo: Bool { !undoHistory.isEmpty }
    var canRedo: Bool { !redoHistory.isEmpty }
    var hasStrokes: Bool { !strokes.isEmpty }
    var hasSelection: Bool { !selectedStrokeIDs.isEmpty }

    // MARK: - Init

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let openByDefault = defaults.bool(forKey: WhiteboardPreferences.Keys.enabledByDefault)
        self.isOpen = openByDefault
        self.alwaysShowBubble = defaults.bool(forKey: WhiteboardPreferences.Keys.alwaysShowBubble)

        let storedStyle = defaults.string(forKey: WhiteboardPreferences.Keys.inkStyle)
            .flatMap(WhiteboardInkStyle.init(rawValue:)) ?? .fountain
        self.penStyle = storedStyle.isHighlighter ? .fountain : storedStyle

        if let toolRaw = defaults.string(forKey: WhiteboardPreferences.Keys.selectedTool),
           let tool = WhiteboardTool(rawValue: toolRaw) {
            self.selectedTool = tool
        } else {
            self.selectedTool = storedStyle == .highlighter ? .highlighter : .pen
        }

        if defaults.object(forKey: WhiteboardPreferences.Keys.stability) != nil {
            self.stability = min(max(defaults.double(forKey: WhiteboardPreferences.Keys.stability), 0), 1)
        } else {
            self.stability = 0.45
        }

        let penW = defaults.double(forKey: WhiteboardPreferences.Keys.strokeWidth)
        self.strokeWidth = penW > 0 ? penW : 3.0
        let hiW = defaults.double(forKey: WhiteboardPreferences.Keys.highlighterWidth)
        self.highlighterWidth = hiW > 0 ? hiW : 18.0

        self.penColorId = defaults.string(forKey: WhiteboardPreferences.Keys.inkColorId)
            ?? WhiteboardInkColor.adaptive.rawValue
        self.highlighterColorId = defaults.string(forKey: WhiteboardPreferences.Keys.highlighterColorId)
            ?? WhiteboardInkColor.highlightYellow.rawValue

        self.stylusOnly = defaults.bool(forKey: WhiteboardPreferences.Keys.stylusOnly)
        if defaults.object(forKey: WhiteboardPreferences.Keys.holdToSnapShapes) != nil {
            self.holdToSnapShapes = defaults.bool(forKey: WhiteboardPreferences.Keys.holdToSnapShapes)
        } else {
            self.holdToSnapShapes = true
        }

        self.eraserMode = defaults.string(forKey: WhiteboardPreferences.Keys.eraserMode)
            .flatMap(WhiteboardEraserMode.init(rawValue:)) ?? .stroke
        self.backgroundMode = defaults.string(forKey: WhiteboardPreferences.Keys.backgroundMode)
            .flatMap(WhiteboardBackgroundMode.init(rawValue:)) ?? .transparent
        self.persistPerCard = defaults.bool(forKey: WhiteboardPreferences.Keys.persistPerCard)

        if defaults.object(forKey: WhiteboardPreferences.Keys.toolbarExpanded) != nil {
            self.isToolbarExpanded = defaults.bool(forKey: WhiteboardPreferences.Keys.toolbarExpanded)
        } else {
            self.isToolbarExpanded = true
        }

        if defaults.object(forKey: WhiteboardPreferences.Keys.bubblePositionX) != nil {
            self.bubbleNormalizedX = min(max(defaults.double(forKey: WhiteboardPreferences.Keys.bubblePositionX), 0.05), 0.95)
        } else {
            self.bubbleNormalizedX = 0.88
        }
        if defaults.object(forKey: WhiteboardPreferences.Keys.bubblePositionY) != nil {
            self.bubbleNormalizedY = min(max(defaults.double(forKey: WhiteboardPreferences.Keys.bubblePositionY), 0.08), 0.92)
        } else {
            self.bubbleNormalizedY = 0.14
        }
    }

    // MARK: - Controls

    func toggleOpen() {
        isOpen.toggle()
        if isOpen {
            if selectedTool == .pan { selectedTool = .pen }
            isInkHidden = false
            isToolbarExpanded = true
        } else {
            clearSelection()
        }
    }

    func openFromBubble() {
        isOpen = true
        isInkHidden = false
        if selectedTool == .pan { selectedTool = .pen }
        isToolbarExpanded = true
    }

    func selectTool(_ tool: WhiteboardTool) {
        if tool != .lasso {
            clearSelection()
        }
        selectedTool = tool
        if !isOpen && tool != .pan {
            isOpen = true
        }
    }

    func selectStyle(_ style: WhiteboardInkStyle) {
        if style == .highlighter {
            selectedTool = .highlighter
        } else {
            penStyle = style
            selectedTool = .pen
        }
        clearSelection()
    }

    func toggleEraser() {
        selectedTool = (selectedTool == .eraser) ? .pen : .eraser
        clearSelection()
    }

    func resetZoom() {
        canvasZoomScale = 1.0
        resetZoomRequestID += 1
    }

    // MARK: - Stroke Mutations & History

    private func pushHistorySnapshot() {
        undoHistory.append(strokes)
        if undoHistory.count > Self.maxHistoryDepth {
            undoHistory.removeFirst(undoHistory.count - Self.maxHistoryDepth)
        }
        redoHistory.removeAll()
    }

    func commitStroke(_ stroke: InkStroke) {
        guard !stroke.samples.isEmpty else { return }
        pushHistorySnapshot()
        strokes.append(stroke)
        lastAppendedStrokeID = stroke.id
        revision += 1
        saveIfNeeded()
    }

    func erase(at point: CGPoint, in canvasSize: CGSize) {
        guard !strokes.isEmpty else { return }
        var next = strokes
        var changed = false
        switch eraserMode {
        case .stroke:
            let before = next.count
            next.removeAll { WhiteboardInkGeometry.hitTest(stroke: $0, point: point, in: canvasSize) }
            changed = next.count != before
        case .pixel:
            var rebuilt: [InkStroke] = []
            rebuilt.reserveCapacity(next.count)
            for stroke in next {
                let split = WhiteboardInkGeometry.splitStroke(stroke, erasingAt: point, radius: 14, in: canvasSize)
                if split.count != 1 || split.first?.id != stroke.id {
                    changed = true
                }
                rebuilt.append(contentsOf: split)
            }
            if changed { next = rebuilt }
        }
        if changed {
            pushHistorySnapshot()
            strokes = next
            selectedStrokeIDs.formIntersection(Set(strokes.map(\.id)))
            lastAppendedStrokeID = nil
            revision += 1
            saveIfNeeded()
        }
    }

    /// Used by continuous eraser drag so one erase gesture becomes a single undo step.
    func eraseDuringDrag(
        at point: CGPoint,
        in canvasSize: CGSize,
        hasPushedCheckpoint: inout Bool
    ) {
        guard !strokes.isEmpty else { return }
        var next = strokes
        var changed = false
        switch eraserMode {
        case .stroke:
            let before = next.count
            next.removeAll { WhiteboardInkGeometry.hitTest(stroke: $0, point: point, in: canvasSize) }
            changed = next.count != before
        case .pixel:
            var rebuilt: [InkStroke] = []
            rebuilt.reserveCapacity(next.count)
            for stroke in next {
                let split = WhiteboardInkGeometry.splitStroke(stroke, erasingAt: point, radius: 14, in: canvasSize)
                if split.count != 1 || split.first?.id != stroke.id {
                    changed = true
                }
                rebuilt.append(contentsOf: split)
            }
            if changed { next = rebuilt }
        }
        if changed {
            if !hasPushedCheckpoint {
                pushHistorySnapshot()
                hasPushedCheckpoint = true
            }
            strokes = next
            lastAppendedStrokeID = nil
            revision += 1
            saveIfNeeded()
        }
    }

    func undo() {
        guard let previous = undoHistory.popLast() else { return }
        redoHistory.append(strokes)
        strokes = previous
        clearSelection()
        lastAppendedStrokeID = nil
        revision += 1
        saveIfNeeded()
    }

    func redo() {
        guard let next = redoHistory.popLast() else { return }
        undoHistory.append(strokes)
        strokes = next
        clearSelection()
        lastAppendedStrokeID = nil
        revision += 1
        saveIfNeeded()
    }

    func clear() {
        guard !strokes.isEmpty else { return }
        pushHistorySnapshot()
        strokes.removeAll()
        clearSelection()
        lastAppendedStrokeID = nil
        revision += 1
        saveIfNeeded()
    }

    // MARK: - Lasso Selection Operations

    func selectStrokes(in polygon: [CGPoint], canvasSize: CGSize) {
        let matched = Set(
            strokes
                .filter { WhiteboardInkGeometry.strokeIntersectsLasso($0, polygon: polygon, in: canvasSize) }
                .map(\.id)
        )
        selectedStrokeIDs = matched
        updateSelectionBounds(in: canvasSize)
    }

    func selectStroke(at point: CGPoint, canvasSize: CGSize) {
        if let hit = strokes.last(where: { WhiteboardInkGeometry.hitTest(stroke: $0, point: point, in: canvasSize) }) {
            selectedStrokeIDs = [hit.id]
        } else {
            selectedStrokeIDs.removeAll()
        }
        updateSelectionBounds(in: canvasSize)
    }

    func clearSelection() {
        guard !selectedStrokeIDs.isEmpty || selectionCanvasBounds != .zero else { return }
        selectedStrokeIDs.removeAll()
        selectionCanvasBounds = .zero
    }

    func updateSelectionBounds(in canvasSize: CGSize) {
        guard !selectedStrokeIDs.isEmpty else {
            selectionCanvasBounds = .zero
            return
        }
        var union = CGRect.null
        for stroke in strokes where selectedStrokeIDs.contains(stroke.id) {
            union = union.union(stroke.boundingBox(in: canvasSize))
        }
        selectionCanvasBounds = union.isNull ? .zero : union.insetBy(dx: -6, dy: -6)
    }

    func beginSelectionTransform() {
        guard !selectedStrokeIDs.isEmpty else { return }
        pushHistorySnapshot()
    }

    func translateSelection(by delta: CGSize, in canvasSize: CGSize) {
        guard !selectedStrokeIDs.isEmpty else { return }
        for i in strokes.indices where selectedStrokeIDs.contains(strokes[i].id) {
            strokes[i] = strokes[i].translated(by: delta, in: canvasSize)
        }
        lastAppendedStrokeID = nil
        revision += 1
        updateSelectionBounds(in: canvasSize)
    }

    func scaleSelection(by factor: CGFloat, around anchor: CGPoint, in canvasSize: CGSize) {
        guard !selectedStrokeIDs.isEmpty else { return }
        for i in strokes.indices where selectedStrokeIDs.contains(strokes[i].id) {
            strokes[i] = strokes[i].scaled(by: factor, around: anchor, in: canvasSize)
        }
        lastAppendedStrokeID = nil
        revision += 1
        updateSelectionBounds(in: canvasSize)
    }

    func applyResizedStrokes(_ updatedByID: [UUID: InkStroke], in canvasSize: CGSize) {
        guard !updatedByID.isEmpty else { return }
        for i in strokes.indices {
            if let updated = updatedByID[strokes[i].id] {
                strokes[i] = updated
            }
        }
        lastAppendedStrokeID = nil
        revision += 1
        updateSelectionBounds(in: canvasSize)
    }

    func endSelectionTransform() {
        saveIfNeeded()
    }

    func recolorSelection(to colorId: String) {
        guard !selectedStrokeIDs.isEmpty else { return }
        pushHistorySnapshot()
        for i in strokes.indices where selectedStrokeIDs.contains(strokes[i].id) {
            strokes[i].colorId = colorId
        }
        lastAppendedStrokeID = nil
        revision += 1
        saveIfNeeded()
    }

    func duplicateSelection(in canvasSize: CGSize) {
        guard !selectedStrokeIDs.isEmpty else { return }
        let selected = strokes.filter { selectedStrokeIDs.contains($0.id) }
        guard !selected.isEmpty else { return }
        pushHistorySnapshot()
        var newIDs: Set<UUID> = []
        for s in selected {
            var copy = s.translated(by: CGSize(width: 18, height: 18), in: canvasSize)
            copy.id = UUID()
            strokes.append(copy)
            newIDs.insert(copy.id)
        }
        selectedStrokeIDs = newIDs
        lastAppendedStrokeID = nil
        revision += 1
        updateSelectionBounds(in: canvasSize)
        saveIfNeeded()
    }

    func deleteSelection() {
        guard !selectedStrokeIDs.isEmpty else { return }
        pushHistorySnapshot()
        strokes.removeAll { selectedStrokeIDs.contains($0.id) }
        clearSelection()
        lastAppendedStrokeID = nil
        revision += 1
        saveIfNeeded()
    }

    // MARK: - Card Lifecycle

    func switchToCard(_ cardId: CardID?) {
        guard cardId != activeCardId else { return }
        if persistPerCard, let prev = activeCardId {
            WhiteboardAnnotationStore.save(strokes, for: prev)
        }
        activeCardId = cardId
        undoHistory.removeAll()
        redoHistory.removeAll()
        clearSelection()
        lastAppendedStrokeID = nil
        if persistPerCard, let cardId {
            strokes = WhiteboardAnnotationStore.load(cardId: cardId)
        } else {
            strokes.removeAll()
        }
        revision += 1
    }

    private func saveIfNeeded() {
        guard persistPerCard, let activeCardId else { return }
        WhiteboardAnnotationStore.save(strokes, for: activeCardId)
    }
}
