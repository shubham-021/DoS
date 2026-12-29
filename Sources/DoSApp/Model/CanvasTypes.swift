import AppKit
import CoreGraphics
import SwiftUI

enum CanvasMode: String, CaseIterable, Sendable, Codable {
    case liveGlass
    case whiteboard

    var title: String {
        switch self {
        case .liveGlass: return "Live Glass"
        case .whiteboard: return "Whiteboard"
        }
    }

    var systemImage: String {
        switch self {
        case .liveGlass: return "rectangle.dashed"
        case .whiteboard: return "rectangle.inset.filled"
        }
    }
}

enum WhiteboardGrid: String, CaseIterable, Sendable, Codable {
    case none
    case dots
    case squares

    var title: String {
        switch self {
        case .none: return "No Grid"
        case .dots: return "Dot Grid"
        case .squares: return "Square Grid"
        }
    }
}

enum WhiteboardTheme: String, CaseIterable, Sendable, Codable {
    case charcoal
    case paper

    var title: String {
        switch self {
        case .charcoal: return "Dark Slate"
        case .paper: return "Warm Paper"
        }
    }

    var backgroundColor: NSColor {
        backgroundColor(dimAmount: 0.22)
    }

    func backgroundColor(dimAmount: CGFloat) -> NSColor {
        switch self {
        case .charcoal:
            return NSColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 1.0)
        case .paper:
            let clamped = min(max(dimAmount, 0.0), 0.75)
            let r = 0.91 - clamped * (0.91 - 0.48) / 0.75
            let g = 0.89 - clamped * (0.89 - 0.46) / 0.75
            let b = 0.84 - clamped * (0.84 - 0.43) / 0.75
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        }
    }

    var gridColor: NSColor {
        gridColor(dimAmount: 0.22)
    }

    func gridColor(dimAmount: CGFloat) -> NSColor {
        switch self {
        case .charcoal:
            return NSColor.white.withAlphaComponent(0.14)
        case .paper:
            let alpha = 0.14 + min(max(dimAmount, 0.0), 0.75) * 0.08
            return NSColor.black.withAlphaComponent(alpha)
        }
    }
}

enum ToolbarOrientation: String, CaseIterable, Sendable, Codable {
    case horizontal
    case vertical

    var title: String {
        switch self {
        case .horizontal: return "Horizontal"
        case .vertical: return "Vertical"
        }
    }

    mutating func toggle() {
        self = (self == .horizontal) ? .vertical : .horizontal
    }
}

struct HotKeyBinding: Codable, Equatable, Sendable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    static let defaultToggleDraw = HotKeyBinding(
        keyCode: 0x02,
        carbonModifiers: 0x1000 | 0x0800
    )

    static let defaultLockDraw = HotKeyBinding(
        keyCode: 0x25,
        carbonModifiers: 0x1000 | 0x0800
    )

    var displayString: String {
        var parts = ""
        if (carbonModifiers & 0x1000) != 0 { parts += "⌃" }
        if (carbonModifiers & 0x0800) != 0 { parts += "⌥" }
        if (carbonModifiers & 0x0200) != 0 { parts += "⇧" }
        if (carbonModifiers & 0x0100) != 0 { parts += "⌘" }
        parts += Self.keyLabel(for: keyCode)
        return parts
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.control) { mask |= 0x1000 }
        if flags.contains(.option) { mask |= 0x0800 }
        if flags.contains(.shift) { mask |= 0x0200 }
        if flags.contains(.command) { mask |= 0x0100 }
        return mask
    }

    static func keyLabel(for keyCode: UInt32) -> String {
        let map: [UInt32: String] = [
            0x00: "A", 0x0B: "B", 0x08: "C", 0x02: "D", 0x0E: "E", 0x03: "F",
            0x05: "G", 0x04: "H", 0x22: "I", 0x26: "J", 0x28: "K", 0x25: "L",
            0x2E: "M", 0x2D: "N", 0x1F: "O", 0x23: "P", 0x0C: "Q", 0x0F: "R",
            0x01: "S", 0x11: "T", 0x20: "U", 0x09: "V", 0x0D: "W", 0x07: "X",
            0x10: "Y", 0x06: "Z",
            0x1D: "0", 0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4",
            0x17: "5", 0x16: "6", 0x1A: "7", 0x1C: "8", 0x19: "9",
            0x31: "Space", 0x24: "Return", 0x30: "Tab", 0x35: "Esc",
            0x7A: "F1", 0x78: "F2", 0x63: "F3", 0x76: "F4", 0x60: "F5", 0x61: "F6",
            0x62: "F7", 0x64: "F8", 0x65: "F9", 0x6D: "F10", 0x67: "F11", 0x6F: "F12",
            0x1B: "-", 0x18: "=", 0x21: "[", 0x1E: "]", 0x2A: "\\",
            0x29: ";", 0x27: "'", 0x2B: ",", 0x2F: ".", 0x2C: "/", 0x32: "`"
        ]
        return map[keyCode] ?? "Key(\(keyCode))"
    }
}

enum ToolKind: String, CaseIterable, Sendable, Codable {
    case select
    case pen
    case rectangle
    case diamond
    case ellipse
    case line
    case arrow
    case text
    case stickyNote
    case frame
    case eraser

    var title: String {
        switch self {
        case .select: return "Select"
        case .pen: return "Ink"
        case .rectangle: return "Box"
        case .diamond: return "Diamond"
        case .ellipse: return "Ellipse"
        case .line: return "Line"
        case .arrow: return "Arrow"
        case .text: return "Text"
        case .stickyNote: return "Sticky"
        case .frame: return "Frame"
        case .eraser: return "Eraser"
        }
    }

    var shortcut: String {
        switch self {
        case .select: return "V"
        case .pen: return "P"
        case .rectangle: return "R"
        case .diamond: return "D"
        case .ellipse: return "O"
        case .line: return "L"
        case .arrow: return "A"
        case .text: return "T"
        case .stickyNote: return "N"
        case .frame: return "F"
        case .eraser: return "E"
        }
    }

    var systemImage: String {
        switch self {
        case .select: return "cursorarrow"
        case .pen: return "pencil.tip"
        case .rectangle: return "rectangle"
        case .diamond: return "diamond"
        case .ellipse: return "circle"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .text: return "textformat"
        case .stickyNote: return "note.text"
        case .frame: return "square.dashed"
        case .eraser: return "eraser"
        }
    }

    var hintBadge: String {
        switch self {
        case .select: return "1"
        case .pen: return "2"
        case .rectangle: return "3"
        case .diamond: return "4"
        case .ellipse: return "5"
        case .line: return "6"
        case .arrow: return "7"
        case .text: return "8"
        case .stickyNote: return "9"
        case .frame: return "0"
        case .eraser: return "E"
        }
    }

    static var wheelTools: [ToolKind] {
        [.select, .pen, .rectangle, .diamond, .ellipse, .arrow, .stickyNote, .eraser]
    }
}

enum StrokeStyleKind: String, CaseIterable, Sendable, Codable {
    case sketchy
    case clean

    var title: String {
        switch self {
        case .sketchy: return "Sketchy"
        case .clean: return "Clean"
        }
    }
}

enum FillPattern: String, CaseIterable, Sendable, Codable {
    case none
    case hachure
    case crossHatch
    case solid

    var title: String {
        switch self {
        case .none: return "Outline"
        case .hachure: return "Hachure"
        case .crossHatch: return "Cross-Hatch"
        case .solid: return "Solid"
        }
    }
}

enum ArrowRouting: String, CaseIterable, Sendable, Codable {
    case straight
    case curved
    case elbow

    var title: String {
        switch self {
        case .straight: return "Straight"
        case .curved: return "Curved"
        case .elbow: return "Elbow"
        }
    }
}

enum HoldToDrawTrigger: String, CaseIterable, Sendable, Codable {
    case rightOption
    case controlOption
    case mouseButton4

    var title: String {
        switch self {
        case .rightOption: return "Right ⌥ Option"
        case .controlOption: return "⌃ Control + ⌥ Option"
        case .mouseButton4: return "Mouse Button 4"
        }
    }
}

enum HintModifierKey: String, CaseIterable, Sendable, Codable {
    case command
    case option
    case control
    case shift

    var title: String {
        switch self {
        case .command: return "⌘ Command"
        case .option: return "⌥ Option"
        case .control: return "⌃ Control"
        case .shift: return "⇧ Shift"
        }
    }

    var symbol: String {
        switch self {
        case .command: return "⌘"
        case .option: return "⌥"
        case .control: return "⌃"
        case .shift: return "⇧"
        }
    }
}

enum InteractionMode: String, Sendable {
    case passthrough
    case hoveringElement
    case holdToDraw
    case locked
    case presentationLocked

    var label: String {
        switch self {
        case .passthrough: return "Passthrough"
        case .hoveringElement: return "Smart Hover"
        case .holdToDraw: return "Hold-to-Draw"
        case .locked: return "Locked Canvas"
        case .presentationLocked: return "Presentation Lock"
        }
    }
}

struct RGBAColor: Codable, Equatable, Hashable, Sendable {
    var red: CGFloat
    var green: CGFloat
    var blue: CGFloat
    var alpha: CGFloat

    init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    init?(hex: String) {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed == "transparent" {
            self = .clear
            return
        }
        let cleaned = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        guard cleaned.count == 6 || cleaned.count == 8, let raw = UInt64(cleaned, radix: 16) else {
            return nil
        }
        if cleaned.count == 6 {
            self.red = CGFloat((raw >> 16) & 0xff) / 255.0
            self.green = CGFloat((raw >> 8) & 0xff) / 255.0
            self.blue = CGFloat(raw & 0xff) / 255.0
            self.alpha = 1.0
        } else {
            self.red = CGFloat((raw >> 24) & 0xff) / 255.0
            self.green = CGFloat((raw >> 16) & 0xff) / 255.0
            self.blue = CGFloat((raw >> 8) & 0xff) / 255.0
            self.alpha = CGFloat(raw & 0xff) / 255.0
        }
    }

    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    var cgColor: CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    var hexString: String {
        if alpha <= 0.001 { return "transparent" }
        let r = Int(round(min(max(red, 0), 1) * 255))
        let g = Int(round(min(max(green, 0), 1) * 255))
        let b = Int(round(min(max(blue, 0), 1) * 255))
        return String(format: "#%02x%02x%02x", r, g, b)
    }

    static let clear = RGBAColor(red: 0, green: 0, blue: 0, alpha: 0)
    static let coral = RGBAColor(red: 0.98, green: 0.34, blue: 0.33)
    static let amber = RGBAColor(red: 0.98, green: 0.72, blue: 0.19)
    static let emerald = RGBAColor(red: 0.22, green: 0.82, blue: 0.55)
    static let sky = RGBAColor(red: 0.26, green: 0.64, blue: 0.98)
    static let violet = RGBAColor(red: 0.67, green: 0.45, blue: 0.98)
    static let chalkWhite = RGBAColor(red: 0.96, green: 0.97, blue: 0.98)
    static let inkBlack = RGBAColor(red: 0.12, green: 0.13, blue: 0.15)

    static let palette: [(name: String, color: RGBAColor)] = [
        ("Coral", .coral),
        ("Amber", .amber),
        ("Emerald", .emerald),
        ("Sky", .sky),
        ("Violet", .violet),
        ("White", .chalkWhite),
        ("Ink", .inkBlack)
    ]
}

struct InkSample: Codable, Equatable, Sendable {
    var x: CGFloat
    var y: CGFloat
    var pressure: CGFloat
    var timestamp: TimeInterval

    var point: CGPoint {
        get { CGPoint(x: x, y: y) }
        set {
            x = newValue.x
            y = newValue.y
        }
    }

    init(point: CGPoint, pressure: CGFloat = 0.5, timestamp: TimeInterval = 0) {
        self.x = point.x
        self.y = point.y
        self.pressure = pressure
        self.timestamp = timestamp
    }
}

struct Camera: Equatable, Codable, Sendable {
    var offset: CGPoint = .zero
    var zoom: CGFloat = 1.0

    static let identity = Camera()
    static let minZoom: CGFloat = 0.15
    static let maxZoom: CGFloat = 8.0

    func worldToDesktop(_ world: CGPoint) -> CGPoint {
        CGPoint(
            x: world.x * zoom + offset.x,
            y: world.y * zoom + offset.y
        )
    }

    func desktopToWorld(_ desktop: CGPoint) -> CGPoint {
        CGPoint(
            x: (desktop.x - offset.x) / zoom,
            y: (desktop.y - offset.y) / zoom
        )
    }

    func worldToDesktop(_ rect: CGRect) -> CGRect {
        let origin = worldToDesktop(rect.origin)
        return CGRect(
            x: origin.x,
            y: origin.y,
            width: rect.width * zoom,
            height: rect.height * zoom
        )
    }

    mutating func zoom(by factor: CGFloat, aroundDesktopPoint anchor: CGPoint) {
        let worldAnchor = desktopToWorld(anchor)
        let clamped = min(max(zoom * factor, Self.minZoom), Self.maxZoom)
        zoom = clamped
        offset = CGPoint(
            x: anchor.x - worldAnchor.x * zoom,
            y: anchor.y - worldAnchor.y * zoom
        )
    }

    var isAtHomeFrame: Bool {
        abs(zoom - 1.0) < 0.001 && abs(offset.x) < 0.5 && abs(offset.y) < 0.5
    }
}
