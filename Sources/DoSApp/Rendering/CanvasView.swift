import AppKit
import CoreGraphics

@MainActor
final class CanvasView: NSView, NSTextViewDelegate {
    let screenID: CGDirectDisplayID
    unowned let coordinator: DoSCoordinator

    private var activeEditor: NSTextView?
    private var editingElementID: UUID?
    private var isTempPanningCursor = false
    private var dragInteraction: DragInteraction?
    private var activeMarqueeRect: CGRect?

    private enum HandleKind {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
        case lineStart, lineEnd, curveMidpoint
    }

    private enum DragInteraction {
        case drawingNew(anchorWorld: CGPoint, didDrag: Bool)
        case movingSelection(initialByID: [UUID: CanvasElement], startWorld: CGPoint)
        case resizingSingle(id: UUID, initialElement: CanvasElement, handle: HandleKind, startWorld: CGPoint)
        case resizingGroup(initialByID: [UUID: CanvasElement], initialGroupBox: CGRect, handle: HandleKind)
        case marquee(anchorWorld: CGPoint, currentWorld: CGPoint, additive: Bool)
        case panning(lastDesktop: CGPoint)
        case erasing
    }

    init(screenID: CGDirectDisplayID, coordinator: DoSCoordinator, frame: NSRect) {
        self.screenID = screenID
        self.coordinator = coordinator
        super.init(frame: frame)
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func draw(_ dirtyRect: NSRect) {
        let startTime = CFAbsoluteTimeGetCurrent()
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)

        switch coordinator.canvasMode {
        case .liveGlass:
            break
        case .whiteboard:
            let bg = coordinator.whiteboardTheme
                .backgroundColor(dimAmount: coordinator.whiteboardDim)
                .withAlphaComponent(coordinator.whiteboardOpacity)
            ctx.setFillColor(bg.cgColor)
            ctx.fill(bounds)
            drawWhiteboardGrid(in: ctx)
        }

        let screenTopLeft = coordinator.topLeftInDesktop(forScreenID: screenID)
        let camera = coordinator.camera

        ctx.saveGState()
        ctx.translateBy(x: -screenTopLeft.x, y: -screenTopLeft.y)
        ctx.translateBy(x: camera.offset.x, y: camera.offset.y)
        ctx.scaleBy(x: camera.zoom, y: camera.zoom)

        let visibleDesktopRect = CGRect(
            x: screenTopLeft.x + dirtyRect.minX,
            y: screenTopLeft.y + dirtyRect.minY,
            width: dirtyRect.width,
            height: dirtyRect.height
        )
        let visibleTopLeft = camera.desktopToWorld(visibleDesktopRect.origin)
        let visibleWorldRect = CGRect(
            x: visibleTopLeft.x,
            y: visibleTopLeft.y,
            width: visibleDesktopRect.width / camera.zoom,
            height: visibleDesktopRect.height / camera.zoom
        ).insetBy(dx: -48, dy: -48)

        // Render frames behind regular elements.
        for element in coordinator.document.elements where element.kind == .frame {
            if element.boundingBox.insetBy(dx: -36, dy: -36).intersects(visibleWorldRect) {
                RoughPathGenerator.drawElement(element, in: ctx)
            }
        }

        for element in coordinator.document.elements where element.kind != .frame {
            if element.id == editingElementID && element.kind == .text { continue }
            if element.boundingBox.insetBy(dx: -30, dy: -30).intersects(visibleWorldRect) {
                RoughPathGenerator.drawElement(element, in: ctx)
            }
        }

        if let draft = coordinator.draftElement {
            RoughPathGenerator.drawElement(draft, in: ctx)
        }

        if let targetID = coordinator.highlightedBindTargetID,
           let target = coordinator.document.element(id: targetID) {
            let box = target.boundingBox.insetBy(dx: -6 / camera.zoom, dy: -6 / camera.zoom)
            ctx.saveGState()
            ctx.setStrokeColor(RGBAColor.sky.cgColor)
            ctx.setLineWidth(2.0 / camera.zoom)
            ctx.setLineDash(phase: 0, lengths: [6 / camera.zoom, 4 / camera.zoom])
            ctx.stroke(box)
            ctx.restoreGState()
        }

        drawSelectionState(zoom: camera.zoom, in: ctx)

        if let marquee = activeMarqueeRect {
            let norm = marquee.standardized
            let invZoom = 1.0 / camera.zoom
            ctx.saveGState()
            ctx.setFillColor(RGBAColor.sky.nsColor.withAlphaComponent(0.14).cgColor)
            ctx.fill(norm)
            ctx.setStrokeColor(RGBAColor.sky.cgColor)
            ctx.setLineWidth(1.3 * invZoom)
            ctx.setLineDash(phase: 0, lengths: [5 * invZoom, 3 * invZoom])
            ctx.stroke(norm)
            ctx.restoreGState()
        }

        ctx.restoreGState()

        let elapsedMs = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
        coordinator.recordRenderDuration(ms: elapsedMs)
    }

    private func drawSelectionState(zoom: CGFloat, in ctx: CGContext) {
        let selected = coordinator.selectedElementIDs
            .compactMap { coordinator.document.element(id: $0) }
            .filter { $0.id != editingElementID }
        guard !selected.isEmpty else { return }

        let invZoom = 1.0 / zoom
        ctx.saveGState()

        if selected.count == 1, let single = selected.first {
            ctx.setStrokeColor(RGBAColor.sky.cgColor)
            ctx.setLineWidth(1.5 * invZoom)

            if single.isTwoPointShape {
                ctx.setLineDash(phase: 0, lengths: [4 * invZoom, 3 * invZoom])
                if single.arrowRouting == .curved {
                    ctx.move(to: single.startPoint)
                    ctx.addQuadCurve(to: single.endPoint, control: single.effectiveCurveControlPoint)
                } else if single.arrowRouting == .elbow {
                    let pts = single.effectiveElbowPoints
                    if let first = pts.first {
                        ctx.move(to: first)
                        for p in pts.dropFirst() { ctx.addLine(to: p) }
                    }
                } else {
                    ctx.move(to: single.startPoint)
                    ctx.addLine(to: single.endPoint)
                }
                ctx.strokePath()
                ctx.setLineDash(phase: 0, lengths: [])

                drawHandle(at: single.startPoint, invZoom: invZoom, isCircle: true, in: ctx)
                drawHandle(at: single.endPoint, invZoom: invZoom, isCircle: true, in: ctx)

                if single.arrowRouting != .elbow {
                    let midPt = single.arrowRouting == .curved
                        ? single.curveMidpointHandle
                        : CGPoint(x: (single.startPoint.x + single.endPoint.x) * 0.5, y: (single.startPoint.y + single.endPoint.y) * 0.5)
                    drawHandle(at: midPt, invZoom: invZoom, isCircle: true, accent: RGBAColor.amber, in: ctx)
                }
            } else {
                let box = single.boundingBox.insetBy(dx: -5 * invZoom, dy: -5 * invZoom)
                ctx.stroke(box)
                for pt in handlePoints(for: box) {
                    drawHandle(at: pt.point, invZoom: invZoom, isCircle: false, in: ctx)
                }
            }
        } else {
            ctx.setStrokeColor(RGBAColor.sky.nsColor.withAlphaComponent(0.45).cgColor)
            ctx.setLineWidth(1.0 * invZoom)
            for elem in selected {
                ctx.stroke(elem.boundingBox.insetBy(dx: -3 * invZoom, dy: -3 * invZoom))
            }

            let groupBox = unionBox(for: selected).insetBy(dx: -6 * invZoom, dy: -6 * invZoom)
            ctx.setStrokeColor(RGBAColor.sky.cgColor)
            ctx.setLineWidth(1.5 * invZoom)
            ctx.stroke(groupBox)
            for pt in handlePoints(for: groupBox) {
                drawHandle(at: pt.point, invZoom: invZoom, isCircle: false, in: ctx)
            }
        }

        ctx.restoreGState()
    }

    private func drawHandle(at center: CGPoint, invZoom: CGFloat, isCircle: Bool, accent: RGBAColor = .sky, in ctx: CGContext) {
        let r = 4.6 * invZoom
        let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.setStrokeColor(accent.cgColor)
        ctx.setLineWidth(1.6 * invZoom)
        if isCircle {
            ctx.fillEllipse(in: rect)
            ctx.strokeEllipse(in: rect)
        } else {
            ctx.fill(rect)
            ctx.stroke(rect)
        }
    }

    private func unionBox(for elements: [CanvasElement]) -> CGRect {
        guard let first = elements.first else { return .zero }
        return elements.dropFirst().reduce(first.boundingBox) { $0.union($1.boundingBox) }
    }

    private func drawWhiteboardGrid(in ctx: CGContext) {
        let gridKind = coordinator.whiteboardGrid
        guard gridKind != .none else { return }
        let camera = coordinator.camera
        let step = 32.0 * camera.zoom
        guard step >= 8.0 else { return }

        let screenTopLeft = coordinator.topLeftInDesktop(forScreenID: screenID)
        let originX = (camera.offset.x - screenTopLeft.x).truncatingRemainder(dividingBy: step)
        let originY = (camera.offset.y - screenTopLeft.y).truncatingRemainder(dividingBy: step)
        let baseGrid = coordinator.whiteboardTheme.gridColor(dimAmount: coordinator.whiteboardDim)
        let gridColor = baseGrid
            .withAlphaComponent(baseGrid.alphaComponent * min(coordinator.whiteboardOpacity * 1.15, 1.0))

        ctx.saveGState()
        switch gridKind {
        case .none:
            break
        case .dots:
            ctx.setFillColor(gridColor.cgColor)
            let dotR = max(1.0, min(1.8, 1.3 * sqrt(camera.zoom)))
            var x = originX < 0 ? originX + step : originX
            while x <= bounds.width {
                var y = originY < 0 ? originY + step : originY
                while y <= bounds.height {
                    ctx.fillEllipse(in: CGRect(x: x - dotR, y: y - dotR, width: dotR * 2, height: dotR * 2))
                    y += step
                }
                x += step
            }
        case .squares:
            ctx.setStrokeColor(gridColor.cgColor)
            ctx.setLineWidth(1.0)
            var x = originX < 0 ? originX + step : originX
            while x <= bounds.width {
                ctx.move(to: CGPoint(x: x, y: 0))
                ctx.addLine(to: CGPoint(x: x, y: bounds.height))
                x += step
            }
            var y = originY < 0 ? originY + step : originY
            while y <= bounds.height {
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addLine(to: CGPoint(x: bounds.width, y: y))
                y += step
            }
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func handlePoints(for box: CGRect) -> [(kind: HandleKind, point: CGPoint)] {
        [
            (.topLeft, CGPoint(x: box.minX, y: box.minY)),
            (.top, CGPoint(x: box.midX, y: box.minY)),
            (.topRight, CGPoint(x: box.maxX, y: box.minY)),
            (.right, CGPoint(x: box.maxX, y: box.midY)),
            (.bottomRight, CGPoint(x: box.maxX, y: box.maxY)),
            (.bottom, CGPoint(x: box.midX, y: box.maxY)),
            (.bottomLeft, CGPoint(x: box.minX, y: box.maxY)),
            (.left, CGPoint(x: box.minX, y: box.midY))
        ]
    }

    override func mouseDown(with event: NSEvent) {
        if coordinator.isRadialWheelOpen {
            coordinator.dismissRadialWheel(applyHovered: false)
        }
        if activeEditor != nil {
            commitTextEditor()
        }

        let desktopPt = coordinator.desktopPoint(fromGlobalAppKit: NSEvent.mouseLocation)
        let worldPt = coordinator.camera.desktopToWorld(desktopPt)
        let canCreateNew = coordinator.isHoldingToDraw || coordinator.isLockedMode

        if (coordinator.isSpacePanHeld || (event.modifierFlags.contains(.option) && !coordinator.isHoldingToDraw)) && coordinator.isLockedMode {
            isTempPanningCursor = true
            dragInteraction = .panning(lastDesktop: desktopPt)
            coordinator.setPointerDragging(true)
            NSCursor.closedHand.push()
            return
        }

        if !coordinator.isHoldingToDraw {
            let selected = coordinator.selectedElementIDs.compactMap { coordinator.document.element(id: $0) }
            if selected.count == 1, let single = selected.first,
               let handle = hitTestHandle(worldPoint: worldPt, for: single) {
                coordinator.document.recordUndoCheckpoint()
                dragInteraction = .resizingSingle(id: single.id, initialElement: single, handle: handle, startWorld: worldPt)
                coordinator.setPointerDragging(true)
                return
            } else if selected.count > 1 {
                let groupBox = unionBox(for: selected)
                let expandedGroup = groupBox.insetBy(dx: -6 / coordinator.camera.zoom, dy: -6 / coordinator.camera.zoom)
                for (kind, pt) in handlePoints(for: expandedGroup) {
                    if hypot(worldPt.x - pt.x, worldPt.y - pt.y) <= 9.0 / coordinator.camera.zoom {
                        coordinator.document.recordUndoCheckpoint()
                        let byID = Dictionary(uniqueKeysWithValues: selected.map { ($0.id, $0) })
                        dragInteraction = .resizingGroup(initialByID: byID, initialGroupBox: groupBox, handle: kind)
                        coordinator.setPointerDragging(true)
                        return
                    }
                }
            }
        }

        let activeTool = coordinator.activeTool
        let hitTolerance = 8.0 / coordinator.camera.zoom
        let shiftHeld = event.modifierFlags.contains(.shift)

        if !canCreateNew || activeTool == .select {
            if let hit = coordinator.document.hitTest(at: worldPt, tolerance: hitTolerance) {
                if event.clickCount == 2 && hit.supportsTextEditing {
                    coordinator.setSelectedElementIDs([hit.id])
                    beginEditingText(element: hit)
                    return
                }
                if shiftHeld {
                    var next = coordinator.selectedElementIDs
                    if next.contains(hit.id) {
                        next.remove(hit.id)
                    } else {
                        next.insert(hit.id)
                    }
                    coordinator.setSelectedElementIDs(next)
                    if next.isEmpty { return }
                } else if !coordinator.selectedElementIDs.contains(hit.id) {
                    coordinator.setSelectedElementIDs([hit.id])
                }

                var toMove: [UUID: CanvasElement] = [:]
                for id in coordinator.selectedElementIDs {
                    guard let elem = coordinator.document.element(id: id) else { continue }
                    toMove[elem.id] = elem
                    if elem.kind == .frame {
                        for child in coordinator.document.elementsContained(inFrame: elem) {
                            toMove[child.id] = child
                        }
                    }
                }
                coordinator.document.recordUndoCheckpoint()
                dragInteraction = .movingSelection(initialByID: toMove, startWorld: worldPt)
                coordinator.setPointerDragging(true)
                return
            } else {
                if canCreateNew && activeTool == .select {
                    if !shiftHeld {
                        coordinator.setSelectedElementIDs([])
                    }
                    activeMarqueeRect = CGRect(origin: worldPt, size: .zero)
                    dragInteraction = .marquee(anchorWorld: worldPt, currentWorld: worldPt, additive: shiftHeld)
                    coordinator.setPointerDragging(true)
                    coordinator.redrawAllCanvases()
                } else {
                    coordinator.setSelectedElementIDs([])
                }
                return
            }
        }

        if activeTool == .eraser {
            if let hit = coordinator.document.hitTest(at: worldPt, tolerance: hitTolerance) {
                coordinator.document.removeElement(id: hit.id, recordUndo: true)
                coordinator.setSelectedElementIDs([])
                coordinator.redrawAllCanvases()
            }
            dragInteraction = .erasing
            coordinator.setPointerDragging(true)
            return
        }

        if activeTool == .text {
            if let hit = coordinator.document.hitTest(at: worldPt, tolerance: hitTolerance), hit.supportsTextEditing {
                coordinator.setSelectedElementIDs([hit.id])
                beginEditingText(element: hit)
                return
            }
            let defaultBox = CGRect(x: worldPt.x, y: worldPt.y, width: 220 / coordinator.camera.zoom, height: 48 / coordinator.camera.zoom)
            let newText = coordinator.makeElement(kind: .text, frame: defaultBox, start: worldPt, end: worldPt)
            coordinator.document.append(newText, recordUndo: true)
            coordinator.setSelectedElementIDs([newText.id])
            beginEditingText(element: newText)
            return
        }

        coordinator.setSelectedElementIDs([])
        let elementKind: ElementKind = switch activeTool {
        case .pen: .freehand
        case .rectangle: .rectangle
        case .diamond: .diamond
        case .ellipse: .ellipse
        case .line: .line
        case .arrow: .arrow
        case .stickyNote: .stickyNote
        case .frame: .frame
        case .select, .text, .eraser: .freehand
        }

        var draft = coordinator.makeElement(
            kind: elementKind,
            frame: CGRect(origin: worldPt, size: .zero),
            start: worldPt,
            end: worldPt
        )
        if elementKind == .freehand {
            let pressure = event.pressure > 0 ? CGFloat(event.pressure) : 0.5
            draft.points = [InkSample(point: worldPt, pressure: pressure, timestamp: event.timestamp)]
        } else if draft.isTwoPointShape,
                  let target = coordinator.document.findBindableTarget(near: worldPt, excluding: nil, padding: 18 / coordinator.camera.zoom) {
            draft.startBinding = target.binding
            draft.startPoint = target.element.anchorPoint(for: target.binding.normalizedAnchor)
            coordinator.highlightedBindTargetID = target.element.id
        }

        coordinator.draftElement = draft
        dragInteraction = .drawingNew(anchorWorld: worldPt, didDrag: false)
        coordinator.setPointerDragging(true)
        coordinator.redrawAllCanvases()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let interaction = dragInteraction else { return }
        let desktopPt = coordinator.desktopPoint(fromGlobalAppKit: NSEvent.mouseLocation)
        let worldPt = coordinator.camera.desktopToWorld(desktopPt)

        switch interaction {
        case .panning(let lastDesktop):
            let dx = desktopPt.x - lastDesktop.x
            let dy = desktopPt.y - lastDesktop.y
            coordinator.panCamera(by: CGSize(width: dx, height: dy))
            dragInteraction = .panning(lastDesktop: desktopPt)

        case .erasing:
            let tol = 10.0 / coordinator.camera.zoom
            if let hit = coordinator.document.hitTest(at: worldPt, tolerance: tol) {
                coordinator.document.removeElement(id: hit.id, recordUndo: true)
                coordinator.redrawAllCanvases()
            }

        case .marquee(let anchorWorld, _, let additive):
            let rect = CGRect(
                x: min(anchorWorld.x, worldPt.x),
                y: min(anchorWorld.y, worldPt.y),
                width: abs(worldPt.x - anchorWorld.x),
                height: abs(worldPt.y - anchorWorld.y)
            )
            activeMarqueeRect = rect
            dragInteraction = .marquee(anchorWorld: anchorWorld, currentWorld: worldPt, additive: additive)
            coordinator.redrawAllCanvases()

        case .movingSelection(let initialByID, let startWorld):
            let delta = CGSize(width: worldPt.x - startWorld.x, height: worldPt.y - startWorld.y)
            for initial in initialByID.values {
                var moved = initial.translated(by: delta)
                if moved.isTwoPointShape {
                    if let sid = moved.startBinding?.elementID, initialByID[sid] == nil {
                        moved.startBinding = nil
                    }
                    if let eid = moved.endBinding?.elementID, initialByID[eid] == nil {
                        moved.endBinding = nil
                    }
                }
                coordinator.document.updateElement(moved, notifyPersistence: false)
            }
            coordinator.redrawAllCanvases()

        case .resizingSingle(let id, let initial, let handle, _):
            var updated = initial
            if initial.isTwoPointShape {
                switch handle {
                case .lineStart:
                    if let target = coordinator.document.findBindableTarget(near: worldPt, excluding: id, padding: 18 / coordinator.camera.zoom) {
                        updated.startBinding = target.binding
                        updated.startPoint = target.element.anchorPoint(for: target.binding.normalizedAnchor)
                        coordinator.highlightedBindTargetID = target.element.id
                    } else {
                        updated.startBinding = nil
                        updated.startPoint = worldPt
                        coordinator.highlightedBindTargetID = nil
                    }
                case .lineEnd:
                    if let target = coordinator.document.findBindableTarget(near: worldPt, excluding: id, padding: 18 / coordinator.camera.zoom) {
                        updated.endBinding = target.binding
                        updated.endPoint = target.element.anchorPoint(for: target.binding.normalizedAnchor)
                        coordinator.highlightedBindTargetID = target.element.id
                    } else {
                        updated.endBinding = nil
                        updated.endPoint = worldPt
                        coordinator.highlightedBindTargetID = nil
                    }
                case .curveMidpoint:
                    updated.setCurveMidpointHandle(to: worldPt)
                default:
                    break
                }
            } else {
                let newBox = resizedRect(initial.boundingBox, handle: handle, to: worldPt)
                updated = initial.resized(to: newBox)
            }
            coordinator.document.updateElement(updated, notifyPersistence: false)
            coordinator.redrawAllCanvases()

        case .resizingGroup(let initialByID, let initialGroupBox, let handle):
            let newGroupBox = resizedRect(initialGroupBox, handle: handle, to: worldPt)
            let scaleX = initialGroupBox.width > 1 ? newGroupBox.width / initialGroupBox.width : 1
            let scaleY = initialGroupBox.height > 1 ? newGroupBox.height / initialGroupBox.height : 1

            for initial in initialByID.values {
                let origBox = initial.boundingBox
                let mappedBox = CGRect(
                    x: newGroupBox.minX + (origBox.minX - initialGroupBox.minX) * scaleX,
                    y: newGroupBox.minY + (origBox.minY - initialGroupBox.minY) * scaleY,
                    width: max(origBox.width * scaleX, 6),
                    height: max(origBox.height * scaleY, 6)
                )
                coordinator.document.updateElement(initial.resized(to: mappedBox), notifyPersistence: false)
            }
            coordinator.redrawAllCanvases()

        case .drawingNew(let anchorWorld, _):
            guard var draft = coordinator.draftElement else { return }
            dragInteraction = .drawingNew(anchorWorld: anchorWorld, didDrag: true)
            switch draft.kind {
            case .freehand:
                if let last = draft.points.last {
                    let dist = hypot(worldPt.x - last.x, worldPt.y - last.y)
                    if dist >= 1.5 / coordinator.camera.zoom {
                        let pressure = event.pressure > 0 ? CGFloat(event.pressure) : 0.5
                        draft.points.append(InkSample(point: worldPt, pressure: pressure, timestamp: event.timestamp))
                    }
                }
            case .rectangle, .diamond, .ellipse, .text, .stickyNote, .frame:
                var width = worldPt.x - anchorWorld.x
                var height = worldPt.y - anchorWorld.y
                if event.modifierFlags.contains(.shift) {
                    let side = max(abs(width), abs(height))
                    width = width < 0 ? -side : side
                    height = height < 0 ? -side : side
                }
                draft.frame = CGRect(
                    x: width < 0 ? anchorWorld.x + width : anchorWorld.x,
                    y: height < 0 ? anchorWorld.y + height : anchorWorld.y,
                    width: abs(width),
                    height: abs(height)
                )
            case .line, .arrow:
                if let target = coordinator.document.findBindableTarget(near: worldPt, excluding: nil, padding: 18 / coordinator.camera.zoom) {
                    draft.endBinding = target.binding
                    draft.endPoint = target.element.anchorPoint(for: target.binding.normalizedAnchor)
                    coordinator.highlightedBindTargetID = target.element.id
                } else {
                    draft.endBinding = nil
                    draft.endPoint = worldPt
                    coordinator.highlightedBindTargetID = nil
                }
            }
            coordinator.draftElement = draft
            coordinator.redrawAllCanvases()
        }
    }

    override func mouseUp(with event: NSEvent) {
        if isTempPanningCursor {
            NSCursor.pop()
            isTempPanningCursor = false
        }

        let interaction = dragInteraction
        dragInteraction = nil
        activeMarqueeRect = nil
        coordinator.highlightedBindTargetID = nil
        coordinator.setPointerDragging(false)

        defer {
            coordinator.redrawAllCanvases()
        }

        guard let interaction else { return }

        switch interaction {
        case .movingSelection, .resizingSingle, .resizingGroup:
            coordinator.document.notifyChanged()

        case .marquee(let anchorWorld, let currentWorld, let additive):
            let rect = CGRect(
                x: min(anchorWorld.x, currentWorld.x),
                y: min(anchorWorld.y, currentWorld.y),
                width: abs(currentWorld.x - anchorWorld.x),
                height: abs(currentWorld.y - anchorWorld.y)
            )
            if rect.width >= 4 || rect.height >= 4 {
                let hits = Set(coordinator.document.elementsIntersecting(marqueeRect: rect).map(\.id))
                if additive {
                    coordinator.setSelectedElementIDs(coordinator.selectedElementIDs.union(hits))
                } else {
                    coordinator.setSelectedElementIDs(hits)
                }
            }

        case .drawingNew(let anchorWorld, _):
            guard var draft = coordinator.draftElement else { return }
            coordinator.draftElement = nil

            if draft.kind == .stickyNote && draft.frame.width < 14 && draft.frame.height < 14 {
                let inv = 1.0 / coordinator.camera.zoom
                draft.frame = CGRect(x: anchorWorld.x, y: anchorWorld.y, width: 200 * inv, height: 140 * inv)
                coordinator.document.append(draft, recordUndo: true)
                coordinator.setSelectedElementIDs([draft.id])
                beginEditingText(element: draft)
                return
            }

            if draft.kind == .frame && draft.frame.width < 14 && draft.frame.height < 14 {
                let inv = 1.0 / coordinator.camera.zoom
                draft.frame = CGRect(x: anchorWorld.x, y: anchorWorld.y, width: 340 * inv, height: 220 * inv)
                draft.text = "Frame"
                coordinator.document.append(draft, recordUndo: true)
                coordinator.setSelectedElementIDs([draft.id])
                return
            }

            let box = draft.boundingBox
            let isMeaningful: Bool = switch draft.kind {
            case .freehand:
                !draft.points.isEmpty
            case .line, .arrow:
                hypot(draft.endPoint.x - draft.startPoint.x, draft.endPoint.y - draft.startPoint.y) >= 4.0
            case .rectangle, .diamond, .ellipse, .text, .stickyNote, .frame:
                box.width >= 4.0 || box.height >= 4.0
            }

            if isMeaningful {
                if draft.kind == .frame && draft.text.isEmpty {
                    draft.text = "Frame"
                }
                coordinator.document.append(draft, recordUndo: true)
                if draft.kind == .stickyNote {
                    coordinator.setSelectedElementIDs([draft.id])
                    beginEditingText(element: draft)
                } else if coordinator.isLockedMode && !draft.isTwoPointShape && draft.kind != .freehand {
                    coordinator.setSelectedElementIDs([draft.id])
                }
            }

        case .panning, .erasing:
            break
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        coordinator.toggleRadialWheel(atGlobalAppKitPoint: NSEvent.mouseLocation)
    }

    override func scrollWheel(with event: NSEvent) {
        guard coordinator.isLockedMode || coordinator.canvasMode == .whiteboard else { return }
        let desktopPt = coordinator.desktopPoint(fromGlobalAppKit: NSEvent.mouseLocation)
        if event.modifierFlags.contains(.command) {
            let factor = 1.0 + (event.scrollingDeltaY * 0.008)
            coordinator.zoomCamera(by: factor, aroundDesktopPoint: desktopPt)
        } else {
            let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1.0 : 8.0
            coordinator.panCamera(by: CGSize(width: event.scrollingDeltaX * scale, height: event.scrollingDeltaY * scale))
        }
    }

    override func magnify(with event: NSEvent) {
        guard coordinator.isLockedMode || coordinator.canvasMode == .whiteboard else { return }
        let desktopPt = coordinator.desktopPoint(fromGlobalAppKit: NSEvent.mouseLocation)
        coordinator.zoomCamera(by: 1.0 + event.magnification, aroundDesktopPoint: desktopPt)
    }

    func beginEditingText(element: CanvasElement) {
        commitTextEditor()
        editingElementID = element.id
        coordinator.setEditingText(true, onScreenID: screenID)

        let screenTopLeft = coordinator.topLeftInDesktop(forScreenID: screenID)
        let targetWorldRect: CGRect = switch element.kind {
        case .frame:
            element.frameLabelRect
        case .stickyNote:
            element.frame.insetBy(dx: 8, dy: 12)
        default:
            element.frame
        }
        let desktopRect = coordinator.camera.worldToDesktop(targetWorldRect)
        let localRect = CGRect(
            x: desktopRect.minX - screenTopLeft.x,
            y: desktopRect.minY - screenTopLeft.y,
            width: max(desktopRect.width, element.kind == .frame ? 140 : 160),
            height: max(desktopRect.height, element.kind == .frame ? 24 : 44)
        )

        let textView = NSTextView(frame: localRect)
        textView.delegate = self
        textView.string = element.text

        let baseFontSize: CGFloat = switch element.kind {
        case .frame: 12
        case .stickyNote: max(13, element.fontSize * 0.85)
        default: element.fontSize
        }
        let scaledFontSize = baseFontSize * coordinator.camera.zoom
        textView.font = element.kind == .frame
            ? NSFont.systemFont(ofSize: scaledFontSize, weight: .semibold)
            : (NSFont(name: "Marker Felt", size: scaledFontSize) ?? NSFont.systemFont(ofSize: scaledFontSize, weight: .medium))

        let textColor: NSColor = switch element.kind {
        case .stickyNote: RGBAColor.inkBlack.nsColor
        case .frame: NSColor.white
        default: element.strokeColor.nsColor
        }

        textView.textColor = textColor
        textView.insertionPointColor = textColor
        textView.drawsBackground = true
        textView.backgroundColor = element.kind == .stickyNote
            ? NSColor.white.withAlphaComponent(0.35)
            : NSColor.black.withAlphaComponent(0.45)
        textView.isRichText = false
        textView.wantsLayer = true
        textView.layer?.cornerRadius = 6
        textView.layer?.borderColor = RGBAColor.sky.cgColor
        textView.layer?.borderWidth = 1.5
        textView.focusRingType = .none
        textView.textContainerInset = NSSize(width: 4, height: element.kind == .frame ? 2 : 4)

        addSubview(textView)
        activeEditor = textView
        window?.makeKey()
        window?.makeFirstResponder(textView)
        textView.selectAll(nil)
        coordinator.redrawAllCanvases()
    }

    func commitTextEditor() {
        guard let editor = activeEditor, let elementID = editingElementID else { return }
        let content = editor.string.trimmingCharacters(in: .newlines)
        editor.removeFromSuperview()
        activeEditor = nil
        editingElementID = nil
        coordinator.setEditingText(false, onScreenID: screenID)

        guard var elem = coordinator.document.element(id: elementID) else {
            coordinator.redrawAllCanvases()
            return
        }

        if elem.kind == .text && content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            coordinator.document.removeElement(id: elementID, recordUndo: false)
            coordinator.setSelectedElementIDs([])
        } else {
            coordinator.document.recordUndoCheckpoint()
            if elem.kind == .frame {
                elem.text = content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Frame" : content
            } else {
                elem.text = content
            }
            if elem.kind == .text {
                let measured = measureTextSize(content, fontSize: elem.fontSize, maxWidth: max(elem.frame.width, 220))
                elem.frame.size = CGSize(
                    width: max(elem.frame.width, measured.width + 16),
                    height: max(elem.frame.height, measured.height + 12)
                )
            }
            coordinator.document.updateElement(elem)
        }
        coordinator.redrawAllCanvases()
    }

    func textDidChange(_ notification: Notification) {
        guard let editor = activeEditor, let elementID = editingElementID,
              let elem = coordinator.document.element(id: elementID),
              elem.kind == .text || elem.kind == .frame else { return }
        let font = editor.font ?? NSFont.systemFont(ofSize: elem.fontSize)
        let rect = (editor.string as NSString).boundingRect(
            with: NSSize(width: 600, height: 1000),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        )
        var frame = editor.frame
        frame.size.width = max(frame.width, ceil(rect.width) + 24)
        if elem.kind == .text {
            frame.size.height = max(44, ceil(rect.height) + 16)
        }
        editor.frame = frame
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            commitTextEditor()
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            let isFrame = editingElementID.flatMap { coordinator.document.element(id: $0)?.kind } == .frame
            if isFrame || NSApp.currentEvent?.modifierFlags.contains(.command) == true {
                commitTextEditor()
                return true
            }
        }
        return false
    }

    private func measureTextSize(_ text: String, fontSize: CGFloat, maxWidth: CGFloat) -> CGSize {
        let font = NSFont(name: "Marker Felt", size: fontSize)
            ?? NSFont.systemFont(ofSize: fontSize, weight: .medium)
        let rect = (text as NSString).boundingRect(
            with: NSSize(width: max(maxWidth, 320), height: 1200),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        )
        return CGSize(width: ceil(rect.width), height: ceil(rect.height))
    }

    private func hitTestHandle(worldPoint: CGPoint, for element: CanvasElement) -> HandleKind? {
        let tol = 9.0 / coordinator.camera.zoom
        if element.isTwoPointShape {
            if hypot(worldPoint.x - element.startPoint.x, worldPoint.y - element.startPoint.y) <= tol {
                return .lineStart
            }
            if hypot(worldPoint.x - element.endPoint.x, worldPoint.y - element.endPoint.y) <= tol {
                return .lineEnd
            }
            if element.arrowRouting != .elbow {
                let mid = element.arrowRouting == .curved
                    ? element.curveMidpointHandle
                    : CGPoint(x: (element.startPoint.x + element.endPoint.x) * 0.5, y: (element.startPoint.y + element.endPoint.y) * 0.5)
                if hypot(worldPoint.x - mid.x, worldPoint.y - mid.y) <= tol {
                    return .curveMidpoint
                }
            }
            return nil
        }

        let box = element.boundingBox.insetBy(dx: -5 / coordinator.camera.zoom, dy: -5 / coordinator.camera.zoom)
        for (kind, pt) in handlePoints(for: box) {
            if hypot(worldPoint.x - pt.x, worldPoint.y - pt.y) <= tol {
                return kind
            }
        }
        return nil
    }

    private func resizedRect(_ original: CGRect, handle: HandleKind, to point: CGPoint) -> CGRect {
        var minX = original.minX
        var maxX = original.maxX
        var minY = original.minY
        var maxY = original.maxY

        switch handle {
        case .topLeft: minX = point.x; minY = point.y
        case .top: minY = point.y
        case .topRight: maxX = point.x; minY = point.y
        case .right: maxX = point.x
        case .bottomRight: maxX = point.x; maxY = point.y
        case .bottom: maxY = point.y
        case .bottomLeft: minX = point.x; maxY = point.y
        case .left: minX = point.x
        case .lineStart, .lineEnd, .curveMidpoint: break
        }

        let x = min(minX, maxX)
        let y = min(minY, maxY)
        let w = max(abs(maxX - minX), 8)
        let h = max(abs(maxY - minY), 8)
        return CGRect(x: x, y: y, width: w, height: h)
    }
}
