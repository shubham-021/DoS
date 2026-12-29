import CoreGraphics
import Foundation

@MainActor
final class CanvasDocument {
    private(set) var elements: [CanvasElement] = []
    private var undoStack: [[CanvasElement]] = []
    private var redoStack: [[CanvasElement]] = []
    private let maxUndoCount = 100

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var onDocumentDidChange: (() -> Void)?

    func loadElements(_ newElements: [CanvasElement], clearHistory: Bool = true) {
        elements = newElements
        if clearHistory {
            undoStack.removeAll()
            redoStack.removeAll()
        }
        onDocumentDidChange?()
    }

    func recordUndoCheckpoint() {
        if undoStack.last == elements { return }
        undoStack.append(elements)
        if undoStack.count > maxUndoCount {
            undoStack.removeFirst(undoStack.count - maxUndoCount)
        }
        redoStack.removeAll()
    }

    @discardableResult
    func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(elements)
        elements = previous
        onDocumentDidChange?()
        return true
    }

    @discardableResult
    func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(elements)
        elements = next
        onDocumentDidChange?()
        return true
    }

    func append(_ element: CanvasElement, recordUndo: Bool = true) {
        if recordUndo {
            recordUndoCheckpoint()
        }
        elements.append(element)
        onDocumentDidChange?()
    }

    func appendContents(of newElements: [CanvasElement], recordUndo: Bool = true) {
        guard !newElements.isEmpty else { return }
        if recordUndo {
            recordUndoCheckpoint()
        }
        elements.append(contentsOf: newElements)
        onDocumentDidChange?()
    }

    func element(id: UUID) -> CanvasElement? {
        elements.first(where: { $0.id == id })
    }

    func updateElement(_ updated: CanvasElement, notifyPersistence: Bool = true) {
        guard let idx = elements.firstIndex(where: { $0.id == updated.id }) else { return }
        elements[idx] = updated
        if updated.isBindableShape {
            syncBoundArrows(for: updated)
        }
        if notifyPersistence {
            onDocumentDidChange?()
        }
    }

    func notifyChanged() {
        onDocumentDidChange?()
    }

    func removeElement(id: UUID, recordUndo: Bool = true) {
        removeElements(ids: [id], recordUndo: recordUndo)
    }

    func removeElements(ids: Set<UUID>, recordUndo: Bool = true) {
        guard !ids.isEmpty, elements.contains(where: { ids.contains($0.id) }) else { return }
        if recordUndo {
            recordUndoCheckpoint()
        }
        elements.removeAll { ids.contains($0.id) }
        for idx in elements.indices {
            if let sid = elements[idx].startBinding?.elementID, ids.contains(sid) {
                elements[idx].startBinding = nil
            }
            if let eid = elements[idx].endBinding?.elementID, ids.contains(eid) {
                elements[idx].endBinding = nil
            }
        }
        onDocumentDidChange?()
    }

    func clear(recordUndo: Bool = true) {
        guard !elements.isEmpty else { return }
        if recordUndo {
            recordUndoCheckpoint()
        }
        elements.removeAll()
        onDocumentDidChange?()
    }

    func duplicateElements(ids: Set<UUID>, offset: CGSize = CGSize(width: 24, height: 24)) -> [CanvasElement] {
        let originals = elements.filter { ids.contains($0.id) }
        guard !originals.isEmpty else { return [] }

        var idMap: [UUID: UUID] = [:]
        for orig in originals {
            idMap[orig.id] = UUID()
        }

        let clones = originals.map { orig -> CanvasElement in
            var copy = orig.translated(by: offset)
            copy.id = idMap[orig.id] ?? UUID()
            copy.seed = UInt64.random(in: 1...UInt64.max)
            if var sb = copy.startBinding {
                if let mapped = idMap[sb.elementID] {
                    sb.elementID = mapped
                    copy.startBinding = sb
                } else {
                    copy.startBinding = nil
                }
            }
            if var eb = copy.endBinding {
                if let mapped = idMap[eb.elementID] {
                    eb.elementID = mapped
                    copy.endBinding = eb
                } else {
                    copy.endBinding = nil
                }
            }
            return copy
        }

        appendContents(of: clones, recordUndo: true)
        return clones
    }

    func cloneElementsForCopy(ids: Set<UUID>) -> [CanvasElement] {
        elements.filter { ids.contains($0.id) }
    }

    func pasteElements(_ clipboardElements: [CanvasElement], offset: CGSize = CGSize(width: 24, height: 24)) -> [CanvasElement] {
        guard !clipboardElements.isEmpty else { return [] }
        var idMap: [UUID: UUID] = [:]
        for orig in clipboardElements {
            idMap[orig.id] = UUID()
        }
        let pasted = clipboardElements.map { orig -> CanvasElement in
            var copy = orig.translated(by: offset)
            copy.id = idMap[orig.id] ?? UUID()
            copy.seed = UInt64.random(in: 1...UInt64.max)
            if var sb = copy.startBinding {
                if let mapped = idMap[sb.elementID] {
                    sb.elementID = mapped
                    copy.startBinding = sb
                } else {
                    copy.startBinding = nil
                }
            }
            if var eb = copy.endBinding {
                if let mapped = idMap[eb.elementID] {
                    eb.elementID = mapped
                    copy.endBinding = eb
                } else {
                    copy.endBinding = nil
                }
            }
            return copy
        }
        appendContents(of: pasted, recordUndo: true)
        return pasted
    }

    func elementsContained(inFrame frameElement: CanvasElement) -> [CanvasElement] {
        let containerRect = frameElement.frame.standardized
        return elements.filter { candidate in
            guard candidate.id != frameElement.id, candidate.kind != .frame else { return false }
            let box = candidate.boundingBox
            let center = CGPoint(x: box.midX, y: box.midY)
            return containerRect.contains(center)
        }
    }

    func hitTest(at worldPoint: CGPoint, tolerance: CGFloat = 8.0) -> CanvasElement? {
        // Prioritize non-frame elements so shapes inside frames remain selectable.
        for element in elements.reversed() where element.kind != .frame {
            if element.hitTest(point: worldPoint, tolerance: tolerance) {
                return element
            }
        }
        for element in elements.reversed() where element.kind == .frame {
            if element.hitTest(point: worldPoint, tolerance: tolerance) {
                return element
            }
        }
        return nil
    }

    func elementsIntersecting(marqueeRect: CGRect) -> [CanvasElement] {
        let rect = marqueeRect.standardized
        return elements.filter { element in
            if element.kind == .frame {
                return rect.contains(element.frame)
            }
            return element.boundingBox.intersects(rect)
        }
    }

    func findBindableTarget(near worldPoint: CGPoint, excluding elementID: UUID?, padding: CGFloat = 18.0) -> (element: CanvasElement, binding: ArrowBinding)? {
        for element in elements.reversed() {
            guard element.id != elementID, element.isBindableShape else { continue }
            if element.boundingBox.insetBy(dx: -padding, dy: -padding).contains(worldPoint) {
                let binding = element.nearestAnchor(to: worldPoint)
                return (element, binding)
            }
        }
        return nil
    }

    private func syncBoundArrows(for target: CanvasElement) {
        for idx in elements.indices {
            var elem = elements[idx]
            guard elem.isTwoPointShape else { continue }
            var changed = false
            if let startBinding = elem.startBinding, startBinding.elementID == target.id {
                elem.startPoint = target.anchorPoint(for: startBinding.normalizedAnchor)
                changed = true
            }
            if let endBinding = elem.endBinding, endBinding.elementID == target.id {
                elem.endPoint = target.anchorPoint(for: endBinding.normalizedAnchor)
                changed = true
            }
            if changed {
                elements[idx] = elem
            }
        }
    }
}
