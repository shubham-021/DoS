import CoreGraphics
import Foundation
import XCTest
@testable import DoSApp

final class CoreEngineTests: XCTestCase {
    func testCameraRoundTripAndZoomAroundAnchor() {
        var camera = Camera(offset: CGPoint(x: 120, y: -40), zoom: 1.5)
        let worldPt = CGPoint(x: 340, y: 210)
        let desktopPt = camera.worldToDesktop(worldPt)
        let roundTrip = camera.desktopToWorld(desktopPt)
        XCTAssertEqual(roundTrip.x, worldPt.x, accuracy: 0.001)
        XCTAssertEqual(roundTrip.y, worldPt.y, accuracy: 0.001)

        let anchorDesktop = CGPoint(x: 600, y: 400)
        let worldBefore = camera.desktopToWorld(anchorDesktop)
        camera.zoom(by: 1.8, aroundDesktopPoint: anchorDesktop)
        let worldAfter = camera.desktopToWorld(anchorDesktop)
        XCTAssertEqual(worldAfter.x, worldBefore.x, accuracy: 0.001)
        XCTAssertEqual(worldAfter.y, worldBefore.y, accuracy: 0.001)
    }

    func testElementHitTestingIncludingCurvesElbowsAndFrames() {
        let rect = CanvasElement(
            kind: .rectangle,
            frame: CGRect(x: 100, y: 100, width: 200, height: 120)
        )
        XCTAssertTrue(rect.hitTest(point: CGPoint(x: 100, y: 160), tolerance: 8))
        XCTAssertFalse(rect.hitTest(point: CGPoint(x: 200, y: 160), tolerance: 8))

        var curved = CanvasElement(
            kind: .arrow,
            startPoint: CGPoint(x: 0, y: 0),
            endPoint: CGPoint(x: 200, y: 0),
            arrowRouting: .curved
        )
        curved.setCurveMidpointHandle(to: CGPoint(x: 100, y: -60))
        XCTAssertTrue(curved.hitTest(point: CGPoint(x: 100, y: -60), tolerance: 8))
        XCTAssertFalse(curved.hitTest(point: CGPoint(x: 100, y: 0), tolerance: 8))

        let elbow = CanvasElement(
            kind: .arrow,
            startPoint: CGPoint(x: 0, y: 0),
            endPoint: CGPoint(x: 200, y: 100),
            arrowRouting: .elbow
        )
        XCTAssertTrue(elbow.hitTest(point: CGPoint(x: 100, y: 50), tolerance: 8))
        XCTAssertFalse(elbow.hitTest(point: CGPoint(x: 20, y: 80), tolerance: 8))

        let frame = CanvasElement(
            kind: .frame,
            frame: CGRect(x: 300, y: 300, width: 300, height: 200),
            text: "Auth Flow"
        )
        XCTAssertTrue(frame.hitTest(point: CGPoint(x: 330, y: 288), tolerance: 6))
        XCTAssertTrue(frame.hitTest(point: CGPoint(x: 300, y: 400), tolerance: 6))
        XCTAssertFalse(frame.hitTest(point: CGPoint(x: 450, y: 400), tolerance: 6))
    }

    @MainActor
    func testDocumentUndoRedoBoundArrowsAndDuplication() {
        let doc = CanvasDocument()
        let box1 = CanvasElement(kind: .rectangle, frame: CGRect(x: 100, y: 100, width: 100, height: 80))
        let box2 = CanvasElement(kind: .stickyNote, frame: CGRect(x: 320, y: 100, width: 160, height: 100), text: "Note")
        doc.append(box1)
        doc.append(box2)

        let arrow = CanvasElement(
            kind: .arrow,
            startPoint: box1.anchorPoint(for: CGPoint(x: 1.0, y: 0.5)),
            endPoint: box2.anchorPoint(for: CGPoint(x: 0.0, y: 0.5)),
            startBinding: ArrowBinding(elementID: box1.id, normalizedAnchor: CGPoint(x: 1.0, y: 0.5)),
            endBinding: ArrowBinding(elementID: box2.id, normalizedAnchor: CGPoint(x: 0.0, y: 0.5))
        )
        doc.append(arrow)

        doc.recordUndoCheckpoint()
        doc.updateElement(box1.translated(by: CGSize(width: 50, height: 30)))
        XCTAssertEqual(doc.element(id: arrow.id)?.startPoint.x ?? 0, 250, accuracy: 0.01)

        let clones = doc.duplicateElements(ids: [box1.id, box2.id, arrow.id], offset: CGSize(width: 0, height: 200))
        XCTAssertEqual(clones.count, 3)
        let clonedBox1 = clones.first { $0.kind == .rectangle }!
        let clonedArrow = clones.first { $0.kind == .arrow }!
        XCTAssertEqual(clonedArrow.startBinding?.elementID, clonedBox1.id)
        XCTAssertNotEqual(clonedArrow.startBinding?.elementID, box1.id)

        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.elements.count, 3)
    }

    @MainActor
    func testFrameContainmentAndHitPriority() {
        let doc = CanvasDocument()
        let frame = CanvasElement(kind: .frame, frame: CGRect(x: 50, y: 50, width: 400, height: 300), text: "Group")
        let innerBox = CanvasElement(kind: .rectangle, frame: CGRect(x: 120, y: 120, width: 100, height: 80))
        let outerBox = CanvasElement(kind: .rectangle, frame: CGRect(x: 520, y: 120, width: 100, height: 80))

        doc.append(innerBox)
        doc.append(frame)
        doc.append(outerBox)

        let hit = doc.hitTest(at: CGPoint(x: 120, y: 150), tolerance: 8)
        XCTAssertEqual(hit?.id, innerBox.id)

        let contained = doc.elementsContained(inFrame: frame)
        XCTAssertEqual(contained.map(\.id), [innerBox.id])
    }

    func testInkStrokeBuilderProducesValidOutline() {
        let samples = [
            InkSample(point: CGPoint(x: 0, y: 0), pressure: 0.5, timestamp: 0.00),
            InkSample(point: CGPoint(x: 20, y: 10), pressure: 0.6, timestamp: 0.02),
            InkSample(point: CGPoint(x: 45, y: 28), pressure: 0.7, timestamp: 0.04),
            InkSample(point: CGPoint(x: 80, y: 35), pressure: 0.4, timestamp: 0.06)
        ]
        let path = InkStrokeBuilder.buildOutlinePath(samples: samples, baseWidth: 4.0)
        XCTAssertFalse(path.isEmpty)
        XCTAssertGreaterThan(path.boundingBoxOfPath.width, 70)
    }

    func testDoSBoardRoundTripEncodeDecode() throws {
        let box = CanvasElement(
            kind: .rectangle,
            seed: 42,
            frame: CGRect(x: 50, y: 60, width: 140, height: 90),
            strokeColor: .coral,
            fillColor: .amber,
            fillPattern: .hachure
        )
        var curvedArrow = CanvasElement(
            kind: .arrow,
            seed: 99,
            startPoint: CGPoint(x: 190, y: 105),
            endPoint: CGPoint(x: 360, y: 145),
            strokeColor: .sky,
            arrowRouting: .curved,
            startBinding: ArrowBinding(elementID: box.id, normalizedAnchor: CGPoint(x: 1.0, y: 0.5))
        )
        curvedArrow.setCurveMidpointHandle(to: CGPoint(x: 280, y: 60))

        let sticky = CanvasElement(
            kind: .stickyNote,
            frame: CGRect(x: 420, y: 40, width: 180, height: 120),
            text: "Remember this"
        )
        let frame = CanvasElement(
            kind: .frame,
            frame: CGRect(x: 10, y: 10, width: 620, height: 220),
            text: "Overview"
        )

        let data = try DoSBoardCodec.encode(elements: [box, curvedArrow, sticky, frame], boardName: "Test Board")
        let decoded = try DoSBoardCodec.decode(data)

        XCTAssertEqual(decoded.count, 4)
        let decodedBox = decoded.first { $0.kind == .rectangle }
        let decodedArrow = decoded.first { $0.kind == .arrow }
        let decodedSticky = decoded.first { $0.kind == .stickyNote }
        let decodedFrame = decoded.first { $0.kind == .frame }

        XCTAssertEqual(decodedBox?.fillPattern, .hachure)
        XCTAssertEqual(decodedArrow?.arrowRouting, .curved)
        XCTAssertEqual(decodedArrow?.startBinding?.elementID, decodedBox?.id)
        XCTAssertEqual(decodedSticky?.text, "Remember this")
        XCTAssertEqual(decodedFrame?.text, "Overview")
    }

    @MainActor
    func testBoardStorePersistenceAcrossReloads() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("dos-test-\(UUID().uuidString)", isDirectory: true)
        let suiteName = "dos.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            try? FileManager.default.removeItem(at: tempDir)
            defaults.removePersistentDomain(forName: suiteName)
        }

        let box = CanvasElement(kind: .rectangle, frame: CGRect(x: 20, y: 30, width: 100, height: 60))
        do {
            let store = BoardStore(directoryURL: tempDir, userDefaults: defaults)
            store.flushPendingSave(elements: [box])
            _ = store.createBoard(name: "Architecture")
            store.renameActiveBoard(to: "System Design")
        }

        let reloaded = BoardStore(directoryURL: tempDir, userDefaults: defaults)
        XCTAssertEqual(reloaded.boards.count, 2)
        XCTAssertEqual(reloaded.activeBoard.name, "System Design")

        if let firstBoard = reloaded.boards.first(where: { $0.name == "Desktop Canvas" }) {
            let switched = reloaded.switchToBoard(id: firstBoard.id)
            XCTAssertEqual(switched?.elements.count, 1)
            XCTAssertEqual(switched?.elements.first?.id, box.id)
        } else {
            XCTFail("Expected Desktop Canvas board to persist on disk")
        }
    }

    func testWarmPaperDimCurveAndToolbarOrientation() {
        let undimmed = WhiteboardTheme.paper.backgroundColor(dimAmount: 0.0).usingColorSpace(.sRGB)!
        let dimmed = WhiteboardTheme.paper.backgroundColor(dimAmount: 0.75).usingColorSpace(.sRGB)!
        XCTAssertGreaterThan(undimmed.redComponent, dimmed.redComponent + 0.3)
        XCTAssertGreaterThan(undimmed.greenComponent, dimmed.greenComponent + 0.3)

        var orientation = ToolbarOrientation.horizontal
        orientation.toggle()
        XCTAssertEqual(orientation, .vertical)
        orientation.toggle()
        XCTAssertEqual(orientation, .horizontal)
    }

    @MainActor
    func testHotKeyBindingFormattingAndToggleDrawWindow() throws {
        XCTAssertEqual(HotKeyBinding.defaultToggleDraw.displayString, "⌃⌥D")
        XCTAssertEqual(HotKeyBinding.defaultLockDraw.displayString, "⌃⌥L")
        let spaceMods = HotKeyBinding.carbonModifiers(from: [.option, .shift])
        let custom = HotKeyBinding(keyCode: 0x31, carbonModifiers: spaceMods)
        XCTAssertEqual(custom.displayString, "⌥⇧Space")

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("dos-toggle-\(UUID().uuidString)", isDirectory: true)
        let suiteName = "dos.toggle.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            try? FileManager.default.removeItem(at: tempDir)
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = BoardStore(directoryURL: tempDir, userDefaults: defaults)
        let coordinator = DoSCoordinator(boardStore: store, userDefaults: defaults)
        XCTAssertFalse(coordinator.isDrawWindowVisible)
        XCTAssertFalse(coordinator.shouldOverlaysBeVisible)

        coordinator.toggleDrawWindow()
        XCTAssertTrue(coordinator.isDrawWindowVisible)
        XCTAssertTrue(coordinator.isLockedMode)
        XCTAssertTrue(coordinator.shouldOverlaysBeVisible)

        coordinator.toggleLockDraw()
        XCTAssertTrue(coordinator.isDrawWindowVisible)
        XCTAssertFalse(coordinator.isLockedMode)

        coordinator.toggleLockDraw()
        XCTAssertTrue(coordinator.isDrawWindowVisible)
        XCTAssertTrue(coordinator.isLockedMode)

        coordinator.setDrawWindowVisible(false)
        XCTAssertFalse(coordinator.isDrawWindowVisible)
        XCTAssertFalse(coordinator.isLockedMode)
        XCTAssertFalse(coordinator.shouldOverlaysBeVisible)

        coordinator.toggleLockDraw()
        XCTAssertTrue(coordinator.isDrawWindowVisible)
        XCTAssertTrue(coordinator.isLockedMode)
    }

    @MainActor
    func testToolbarHintKeysAndModifierPersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("dos-hint-\(UUID().uuidString)", isDirectory: true)
        let suiteName = "dos.hint.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            try? FileManager.default.removeItem(at: tempDir)
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = BoardStore(directoryURL: tempDir, userDefaults: defaults)
        let coordinator = DoSCoordinator(boardStore: store, userDefaults: defaults)
        XCTAssertEqual(coordinator.toolbarHintModifier, .command)
        coordinator.toolbarHintModifier = .option

        let reloaded = DoSCoordinator(boardStore: store, userDefaults: defaults)
        XCTAssertEqual(reloaded.toolbarHintModifier, .option)

        reloaded.toggleDrawWindow()
        reloaded.setHintModifierHeld(true)
        XCTAssertTrue(reloaded.isHintModifierHeld)

        XCTAssertTrue(reloaded.handleToolbarHintKey(keyCode: 0x12))
        XCTAssertEqual(reloaded.activeTool, .select)
        XCTAssertTrue(reloaded.handleToolbarHintKey(keyCode: 0x1D))
        XCTAssertEqual(reloaded.activeTool, .frame)
        XCTAssertTrue(reloaded.handleToolbarHintKey(keyCode: 0x0E))
        XCTAssertEqual(reloaded.activeTool, .eraser)

        XCTAssertTrue(reloaded.handleToolbarHintKey(keyCode: 0x0D))
        XCTAssertEqual(reloaded.canvasMode, .whiteboard)
        XCTAssertTrue(reloaded.handleToolbarHintKey(keyCode: 0x04))
        XCTAssertTrue(reloaded.isPrivateFromScreenShare)
        XCTAssertTrue(reloaded.handleToolbarHintKey(keyCode: 0x0F))
        XCTAssertEqual(reloaded.toolbarOrientation, .vertical)
    }
}
