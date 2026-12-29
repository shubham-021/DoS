import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit

enum ScreenShareDiagnostic {
    struct ScreenShareVerification: Sendable {
        let isPrivateRequested: Bool
        let overlayWindowsFoundInSCShareableContent: Int
        let scDisplayCount: Int
        let testedSamplePixelChanged: Bool?
        let summary: String
    }

    static func verifyScreenShareVisibility(
        isPrivateRequested: Bool,
        overlayWindowNumbers: [Int]
    ) async throws -> ScreenShareVerification {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let overlayIDs = Set(overlayWindowNumbers.map { CGWindowID($0) })
        let matchedWindows = content.windows.filter { overlayIDs.contains($0.windowID) }

        guard let mainDisplay = content.displays.first else {
            return ScreenShareVerification(
                isPrivateRequested: isPrivateRequested,
                overlayWindowsFoundInSCShareableContent: matchedWindows.count,
                scDisplayCount: 0,
                testedSamplePixelChanged: nil,
                summary: "No display available."
            )
        }

        let rawFilter = SCContentFilter(display: mainDisplay, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.width = mainDisplay.width
        config.height = mainDisplay.height
        config.showsCursor = false
        let rawCapture = try await SCScreenshotManager.captureImage(contentFilter: rawFilter, configuration: config)

        let excludingSelfFilter = SCContentFilter(
            display: mainDisplay,
            excludingWindows: matchedWindows
        )
        let cleanCapture = try await SCScreenshotManager.captureImage(contentFilter: excludingSelfFilter, configuration: config)

        let pixelDiffDetected = imagesDiffer(rawCapture, cleanCapture)
        let summary: String
        if isPrivateRequested {
            if !pixelDiffDetected {
                summary = "Verified: Private mode (sharingType = .none) hid the overlay from unfiltered screen capture."
            } else {
                summary = "Warning: Overlay pixels still appeared in unfiltered capture despite sharingType = .none."
            }
        } else {
            summary = pixelDiffDetected
                ? "Verified: Shared mode (sharingType = .readOnly) IS visible to screen capture."
                : "Shared mode active (draw visible strokes over contrasting content to observe capture diff)."
        }

        return ScreenShareVerification(
            isPrivateRequested: isPrivateRequested,
            overlayWindowsFoundInSCShareableContent: matchedWindows.count,
            scDisplayCount: content.displays.count,
            testedSamplePixelChanged: pixelDiffDetected,
            summary: summary
        )
    }

    private static func imagesDiffer(_ lhs: CGImage, _ rhs: CGImage) -> Bool {
        guard lhs.width == rhs.width, lhs.height == rhs.height,
              let lhsData = lhs.dataProvider?.data,
              let rhsData = rhs.dataProvider?.data else {
            return false
        }
        let lhsLen = CFDataGetLength(lhsData)
        let rhsLen = CFDataGetLength(rhsData)
        guard lhsLen == rhsLen, lhsLen > 0,
              let lhsPtr = CFDataGetBytePtr(lhsData),
              let rhsPtr = CFDataGetBytePtr(rhsData) else {
            return false
        }
        let strideStep = max(4, lhsLen / 20_000)
        var diffCount = 0
        var idx = 0
        while idx + 3 < lhsLen {
            let dr = abs(Int(lhsPtr[idx]) - Int(rhsPtr[idx]))
            let dg = abs(Int(lhsPtr[idx + 1]) - Int(rhsPtr[idx + 1]))
            let db = abs(Int(lhsPtr[idx + 2]) - Int(rhsPtr[idx + 2]))
            if dr + dg + db > 12 {
                diffCount += 1
                if diffCount >= 6 { return true }
            }
            idx += strideStep
        }
        return false
    }
}
