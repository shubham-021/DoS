import Foundation

struct BoardRecord: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var updatedAt: Date
    var elements: [CanvasElement]

    init(id: UUID = UUID(), name: String, updatedAt: Date = Date(), elements: [CanvasElement] = []) {
        self.id = id
        self.name = name
        self.updatedAt = updatedAt
        self.elements = elements
    }
}

struct BoardSummary: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var updatedAt: Date
    var elementCount: Int
}

@MainActor
final class BoardStore {
    let directoryURL: URL
    private let activeBoardIDKey = "dos.activeBoardID"
    private let userDefaults: UserDefaults
    private var saveWorkItem: DispatchWorkItem?

    private(set) var boards: [BoardSummary] = []
    private(set) var activeBoard: BoardRecord

    init(directoryURL: URL? = nil, userDefaults: UserDefaults = .standard) {
        if let directoryURL {
            self.directoryURL = directoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.directoryURL = appSupport.appendingPathComponent("DoS/boards", isDirectory: true)
        }
        self.userDefaults = userDefaults
        self.activeBoard = BoardRecord(name: "Desktop Canvas")
        try? FileManager.default.createDirectory(at: self.directoryURL, withIntermediateDirectories: true)
        loadInitialState()
    }

    private func loadInitialState() {
        let loaded = loadAllBoardsFromDisk()
        if loaded.isEmpty {
            let initial = BoardRecord(name: "Desktop Canvas")
            activeBoard = initial
            saveBoardImmediately(initial)
            refreshSummaries()
            return
        }

        if let savedIDStr = userDefaults.string(forKey: activeBoardIDKey),
           let savedID = UUID(uuidString: savedIDStr),
           let match = loaded.first(where: { $0.id == savedID }) {
            activeBoard = match
        } else {
            activeBoard = loaded[0]
        }
        userDefaults.set(activeBoard.id.uuidString, forKey: activeBoardIDKey)
        refreshSummaries(using: loaded)
    }

    func scheduleSave(elements: [CanvasElement]) {
        activeBoard.elements = elements
        activeBoard.updatedAt = Date()
        updateSummaryForActiveBoard()

        saveWorkItem?.cancel()
        let snapshot = activeBoard
        let item = DispatchWorkItem { [weak self] in
            self?.saveBoardImmediately(snapshot)
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }

    func flushPendingSave(elements: [CanvasElement]) {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        activeBoard.elements = elements
        activeBoard.updatedAt = Date()
        saveBoardImmediately(activeBoard)
        updateSummaryForActiveBoard()
    }

    func createBoard(name: String) -> BoardRecord {
        flushPendingSave(elements: activeBoard.elements)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Board \(boards.count + 1)" : trimmed
        let record = BoardRecord(name: finalName)
        activeBoard = record
        saveBoardImmediately(record)
        userDefaults.set(record.id.uuidString, forKey: activeBoardIDKey)
        refreshSummaries()
        return record
    }

    func switchToBoard(id: UUID) -> BoardRecord? {
        guard id != activeBoard.id else { return activeBoard }
        flushPendingSave(elements: activeBoard.elements)
        guard let loaded = loadBoard(id: id) else { return nil }
        activeBoard = loaded
        userDefaults.set(loaded.id.uuidString, forKey: activeBoardIDKey)
        refreshSummaries()
        return loaded
    }

    func renameActiveBoard(to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        activeBoard.name = trimmed
        activeBoard.updatedAt = Date()
        saveBoardImmediately(activeBoard)
        updateSummaryForActiveBoard()
    }

    func deleteBoard(id: UUID) -> BoardRecord {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        try? FileManager.default.removeItem(at: fileURL(for: id))
        let remaining = loadAllBoardsFromDisk()
        if let next = remaining.first {
            activeBoard = next
        } else {
            let fresh = BoardRecord(name: "Desktop Canvas")
            activeBoard = fresh
            saveBoardImmediately(fresh)
        }
        userDefaults.set(activeBoard.id.uuidString, forKey: activeBoardIDKey)
        refreshSummaries()
        return activeBoard
    }

    private func fileURL(for id: UUID) -> URL {
        directoryURL.appendingPathComponent("\(id.uuidString).json")
    }

    private func saveBoardImmediately(_ board: BoardRecord) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(board) else { return }
        try? data.write(to: fileURL(for: board.id), options: .atomic)
    }

    private func loadBoard(id: UUID) -> BoardRecord? {
        guard let data = try? Data(contentsOf: fileURL(for: id)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(BoardRecord.self, from: data)
    }

    private func loadAllBoardsFromDisk() -> [BoardRecord] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(BoardRecord.self, from: data)
            }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    private func refreshSummaries(using preloaded: [BoardRecord]? = nil) {
        let list = preloaded ?? loadAllBoardsFromDisk()
        boards = list.map {
            BoardSummary(id: $0.id, name: $0.name, updatedAt: $0.updatedAt, elementCount: $0.elements.count)
        }
    }

    private func updateSummaryForActiveBoard() {
        let summary = BoardSummary(
            id: activeBoard.id,
            name: activeBoard.name,
            updatedAt: activeBoard.updatedAt,
            elementCount: activeBoard.elements.count
        )
        if let idx = boards.firstIndex(where: { $0.id == activeBoard.id }) {
            boards[idx] = summary
        } else {
            boards.insert(summary, at: 0)
        }
    }
}
