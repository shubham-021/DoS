import Foundation

enum DoSBoardCodec {
    enum CodecError: Error, LocalizedError {
        case invalidFormat

        var errorDescription: String? {
            "File is not a valid DoS board (.dos) document."
        }
    }

    struct FilePayload: Codable {
        var format: String = "dos-board"
        var version: Int = 1
        var name: String
        var backgroundHex: String
        var elements: [CanvasElement]
    }

    static func encode(
        elements: [CanvasElement],
        boardName: String = "DoS Board",
        backgroundHex: String = "#ffffff"
    ) throws -> Data {
        let payload = FilePayload(
            name: boardName,
            backgroundHex: backgroundHex,
            elements: elements
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(payload)
    }

    static func decode(_ data: Data) throws -> [CanvasElement] {
        let payload = try JSONDecoder().decode(FilePayload.self, from: data)
        guard payload.format == "dos-board" else {
            throw CodecError.invalidFormat
        }
        return payload.elements
    }
}
