# DoS (Draw on Screen)

**DoS** is a pure native macOS (`AppKit`, `SwiftUI`, `CoreGraphics`, `Carbon`, `ScreenCaptureKit`) screen-overlay vector canvas and diagramming app with zero third-party dependencies. It runs quietly from the macOS Menu Bar (`LSUIElement`) and renders a shared virtual desktop coordinate space across all displays and Spaces.

---

## Core Concepts & Options

### Canvas Modes
- **Live Glass** (`⌃⌥W` to toggle): Transparent glass overlay directly over active apps and windows.
- **Whiteboard** (`⌃⌥W`): Slide-down backdrop with adjustable **Opacity**, **Grid** (`No Grid`, `Dot Grid`, `Square Grid`), and **Theme** (`Dark Slate` or `Warm Paper` with a **Dim** slider to soften bright white backgrounds). Automatically locks input for continuous drawing.

### Pointer & Visibility Controls
- **Toggle Draw & Toolbar** (`⌃⌥D` / `Esc` to hide, customizable): Shows or hides the DoS canvas overlay and floating toolbar together.
- **Lock Draw** (`⌃⌥L`, customizable): Captures pointer clicks onto the overlay so dragging draws, selects, or pans instead of clicking underlying apps. Unlocking returns Live Glass to click-through passthrough while keeping your toolbar open. If DoS is hidden, triggering Lock Draw opens DoS and locks drawing immediately.
- **Hold-to-Draw** (`Right ⌥ Option` by default; configurable to `⌃⌥` or `Mouse Button 4` in Settings): Temporarily intercepts pointer events only while held, snapping back to passthrough on release. *(Requires macOS Accessibility permission.)*
- **Smart Hover**: When unlocked in Live Glass, hovering over an existing stroke/shape activates only that element for dragging, resizing, or text editing while leaving the rest of the desktop click-through.
- **Presentation Lock** (`⌃⌥P`): Strictly locks the overlay into passive click-through mode—disables Hold-to-Draw, Smart Hover, and locked capture for distraction-free screen sharing or live demos.
- **Private Mode** (`⌃⌥H`): Sets `NSWindow.SharingType.none` on DoS overlays and toolbars so screen-sharing and recording apps capture the screen behind DoS without seeing your annotations.

### Toolbar, Radial Wheel & Key Hints
- **Toolbar Orientation (`Horizontal` / `Vertical`)**: Rotate between a top bar and a 2-column icon rail with a `Canvas & Style` side flyout.
- **Toolbar Key Hints** (Hold `⌘ Command` by default; `⌥`, `⌃`, or `⇧` in Settings): Smoothly fades toolbar icons and reveals `0–9` and letter badges for single-key triggering. (`A`, `C`, `D`, `O`, `S`, `V` remain reserved for standard `⌘` clipboard/board actions when set to `⌘`.)
- **Radial Wheel** (Hold `Tab` while active): Cursor-centered quick picker for common tools and colors; release `Tab` over an option to select it.

### Vector Canvas & Boards
- **Smart Connectors & Bindings**: `Straight`, `Curved` (drag the midpoint handle to bow), and `Elbow` arrows/lines automatically snap and stay bound to shapes when moved.
- **Frames & Sticky Notes**: Frames group enclosed elements when moved and stay ordered behind non-frame shapes; double-click text, sticky notes, or frame headers to edit inline.
- **Local Boards & `.dos` Files**: Boards auto-save locally to `~/Library/Application Support/DoS/boards/`, and can be exported/imported as `.dos` JSON files (`⌘S` / `⌘O`).

### Settings & Diagnostics
- **Shortcuts & Behavior Settings** (`⌘,` or gear icon): Rebind **Toggle Draw & Toolbar** and **Lock Draw**, choose Hold-to-Draw and Hint Modifier keys, and configure:
  - *Start hidden in Menu Bar on launch*
  - *Enter Draw Mode automatically when toggled open*
  - *Keep drawings visible on screen after pressing Esc*
- **Diagnostics Drawer**: Displays live interaction mode (`Passthrough`, `Smart Hover`, `Hold-to-Draw`, `Locked Canvas`, `Presentation Lock`), `ignoresMouseEvents` / `sharingType` state, Accessibility status, render timing, and **Test Share** (runs `ScreenCaptureKit` to verify `Private` hiding).

---

## Key Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `⌃⌥D` / `Esc` | Open or hide Draw Window & Toolbar *(customizable)* |
| `⌃⌥L` | Lock / Unlock Draw *(customizable)* |
| `⌃⌥W` | Toggle Whiteboard / Live Glass |
| `⌃⌥P` | Toggle Presentation Lock |
| `⌃⌥H` | Toggle Private (hide from screen share) |
| `Tab` (hold) | Open Radial Tool/Color Wheel |
| `Space` + Drag / `⌥` + Drag | Pan canvas *(in Locked Draw mode)* |
| Scroll / Pinch | Pan or zoom around cursor |
| `⌘=` | Reset pan & zoom (`1:1`) |
| `⌘O` / `⌘S` | Import / Export `.dos` board |
| `⌘Z` / `⌘⇧Z` | Undo / Redo |
| `⌘A` / `⌘C` / `⌘V` / `⌘D` / `⌫` | Select All / Copy / Paste / Duplicate / Delete |

---

## Build & Run Commands

**Requirements:** macOS 14.0+, Swift 6.0+ / Xcode Command Line Tools.

### Build & Launch `.app` Bundle
```bash
# Debug build + ad-hoc codesign -> .build/DoS.app
./scripts/build-app.sh

# Release build + ad-hoc codesign -> .build/DoS.app
./scripts/build-app.sh --release

# Launch app
open .build/DoS.app
```

*(Note: Provide `CODESIGN_IDENTITY="..."` before `./scripts/build-app.sh` to sign with a Developer ID certificate instead of ad-hoc.)*

### Verify Code Signature
```bash
codesign --verify --verbose=2 .build/DoS.app
```

### Run Unit Tests
```bash
swift test
```

If running in a sandboxed environment where SwiftPM cannot write to `~/Library/org.swift.swiftpm`, use local build caches:
```bash
mkdir -p .build/tmp .build/clang-cache .build/spm-cache
TMPDIR="$PWD/.build/tmp" CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" swift test \
  --disable-sandbox \
  --manifest-cache local \
  --cache-path "$PWD/.build/spm-cache" \
  -Xswiftc -module-cache-path -Xswiftc "$PWD/.build/clang-cache"
```
