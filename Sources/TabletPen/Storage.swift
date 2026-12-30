import Foundation
import SQLite3
import CryptoKit

// Each package is independent. SQLite's rollback journal makes the manifest,
// ink blocks and original images a single commit, including deletions.
private final class NoteDatabase {
    private let db: OpaquePointer
    private var statements: [String: OpaquePointer] = [:]

    init(_ url: URL, create: Bool = false) throws {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | (create ? SQLITE_OPEN_CREATE : 0)
        guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "SQLite"
            sqlite3_close(handle)
            throw StorageError(message: message)
        }
        db = handle
        sqlite3_busy_timeout(db, 3000)
        if create {
            try execute("CREATE TABLE objects (name TEXT PRIMARY KEY, digest BLOB NOT NULL, body BLOB NOT NULL)")
        }
    }

    deinit {
        for stmt in statements.values { sqlite3_finalize(stmt) }
        sqlite3_close(db)
    }

    private struct StorageError: LocalizedError {
        let message: String
        var errorDescription: String? { "Lỗi lưu trữ ghi chú (SQLite) — " + message }
    }

    private var error: StorageError { StorageError(message: String(cString: sqlite3_errmsg(db))) }

    private func execute(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw error }
    }

    func transaction<T>(write: Bool = false, _ body: () throws -> T) throws -> T {
        if write { try execute("PRAGMA synchronous=FULL") }
        try execute(write ? "BEGIN IMMEDIATE" : "BEGIN")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func statement(_ sql: String, key: String? = nil) throws -> OpaquePointer {
        if statements[sql] == nil {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw error }
            statements[sql] = stmt
        }
        guard let stmt = statements[sql] else { throw error }
        if let key, sqlite3_bind_text(stmt, 1, key, -1, transient) != SQLITE_OK { throw error }
        return stmt
    }

    private var transient: sqlite3_destructor_type { unsafeBitCast(-1, to: sqlite3_destructor_type.self) }

    private func reset(_ stmt: OpaquePointer) {
        sqlite3_reset(stmt)
        sqlite3_clear_bindings(stmt)
    }

    func names() throws -> Set<String> {
        let stmt = try statement("SELECT name FROM objects")
        defer { reset(stmt) }
        var result = Set<String>()
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_DONE: return result
            case SQLITE_ROW:
                guard let name = sqlite3_column_text(stmt, 0) else { throw DocumentError.invalidBook }
                result.insert(String(cString: name))
            default: throw error
            }
        }
    }

    func remove(_ key: String) throws {
        let stmt = try statement("DELETE FROM objects WHERE name=?1", key: key)
        defer { reset(stmt) }
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw error }
    }

    func get(_ key: String) throws -> Data {
        let stmt = try statement("SELECT body, digest FROM objects WHERE name=?1", key: key)
        defer { reset(stmt) }
        let status = sqlite3_step(stmt)
        if status == SQLITE_DONE { throw DocumentError.invalidBook }
        guard status == SQLITE_ROW else { throw error }
        func bytes(_ i: Int32) -> Data {
            guard let p = sqlite3_column_blob(stmt, i) else { return Data() }
            return Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, i)))
        }
        let body = bytes(0)
        guard Data(SHA256.hash(data: body)) == bytes(1) else { throw DocumentError.invalidBook }
        return body
    }

    func put(_ key: String, _ data: Data) throws {
        let stmt = try statement("""
            INSERT INTO objects(name, digest, body) VALUES(?1, ?2, ?3)
            ON CONFLICT(name) DO UPDATE SET digest=excluded.digest, body=excluded.body
            WHERE objects.digest != excluded.digest
            """, key: key)
        defer { reset(stmt) }
        func bind(_ data: Data, at index: Int32) throws {
            let status = data.withUnsafeBytes { raw in
                raw.isEmpty ? sqlite3_bind_zeroblob(stmt, index, 0)
                    : sqlite3_bind_blob64(stmt, index, raw.baseAddress, UInt64(raw.count), transient)
            }
            guard status == SQLITE_OK else { throw error }
        }
        try bind(Data(SHA256.hash(data: data)), at: 2)
        try bind(data, at: 3)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw error }
    }
}

// Version 1. Each block covers at most 128 consecutive items. All words are
// little-endian UInt64, doubles store their exact IEEE 754 bits. A zero word
// denotes the next image placement, otherwise the word is 1 + point count.
private enum InkBlock {
    static let size = 128

    // The block is immutable and shared by all ranges into it. Bounds and
    // finite coordinates are checked while the database transaction is open.
    struct PointRange {
        let item: Int
        let data: Data
        let offset: Int
        let count: Int

        func expand(in items: inout [Item]) {
            guard case .ink(var mark) = items[item] else { preconditionFailure() }
            mark.points = data.withUnsafeBytes { raw in
                (0..<count).map { i in
                    let start = offset + i * 16
                    return CGPoint(x: raw.loadUnaligned(fromByteOffset: start, as: Double.self),
                                   y: raw.loadUnaligned(fromByteOffset: start + 8, as: Double.self))
                }
            }
            items[item] = .ink(mark)
        }
    }

    static func encode(_ items: ArraySlice<Item>) throws -> Data {
        var words = [UInt64]()
        words.reserveCapacity(items.count * 48)
        for item in items {
            guard case .ink(let mark) = item else { words.append(0); continue }
            words.append(UInt64(mark.points.count) + 1)
            words.append(UInt64(bitPattern: Int64(mark.color)))
            words.append(mark.highlight ? 1 : 0)
            words.append(mark.linear.map { $0 ? 1 : 2 } ?? 0)
            switch mark.nib {
            case nil: words.append(0)
            case .fountain: words.append(1)
            case .flat: words.append(2)
            }
            switch mark.dash {
            case nil: words.append(0)
            case .dashed: words.append(1)
            case .dotted: words.append(2)
            case .dashDot: words.append(3)
            }
            words.append(mark.dashPhase == nil ? 0 : 1)
            if let phase = mark.dashPhase { words.append(Double(phase).bitPattern) }
            words.append(Double(mark.width).bitPattern)
            words.append(Double(mark.bounds.origin.x).bitPattern)
            words.append(Double(mark.bounds.origin.y).bitPattern)
            words.append(Double(mark.bounds.width).bitPattern)
            words.append(Double(mark.bounds.height).bitPattern)
            guard mark.width.isFinite, mark.bounds.origin.x.isFinite, mark.bounds.origin.y.isFinite,
                  mark.bounds.width.isFinite, mark.bounds.height.isFinite, mark.dashPhase?.isFinite != false
            else { throw DocumentError.invalidBook }
            for point in mark.points {
                guard point.x.isFinite, point.y.isFinite else { throw DocumentError.invalidBook }
                words.append(Double(point.x).bitPattern)
                words.append(Double(point.y).bitPattern)
            }
        }
        // All supported Mac CPUs are little-endian.
        return words.withUnsafeBytes { Data($0) }
    }

    static func decode(_ data: Data, count: Int, photos: inout ArraySlice<Photo>,
                       into items: inout [Item], deferred: inout [PointRange]?) throws {
        try data.withUnsafeBytes { raw in
            var offset = 0
            func word() throws -> UInt64 {
                guard raw.count - offset >= 8 else { throw DocumentError.invalidBook }
                defer { offset += 8 }
                return UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self))
            }
            func number() throws -> CGFloat {
                let value = Double(bitPattern: try word())
                guard value.isFinite else { throw DocumentError.invalidBook }
                return CGFloat(value)
            }
            for _ in 0..<count {
                let tag = try word()
                if tag == 0 {
                    guard let photo = photos.popFirst() else { throw DocumentError.invalidBook }
                    items.append(.image(photo))
                    continue
                }
                let color = Int(bitPattern: UInt(try word()))
                let highlight = try word(), linear = try word(), nib = try word()
                let dash = try word(), phase = try word()
                guard highlight <= 1, linear <= 2, nib <= 2, dash <= 3, phase <= 1 else {
                    throw DocumentError.invalidBook
                }
                let dashPhase = phase == 0 ? nil : try number()
                let width = try number()
                let bounds = try CGRect(x: number(), y: number(), width: number(), height: number())
                guard tag - 1 <= UInt64((raw.count - offset) / 16) else { throw DocumentError.invalidBook }
                var points = [CGPoint]()
                let n = Int(tag - 1)
                if deferred != nil {
                    deferred?.append(PointRange(item: items.count, data: data, offset: offset, count: n))
                    for _ in 0..<(2 * n) { _ = try number() }
                } else {
                    points.reserveCapacity(n)
                    for _ in 0..<n { points.append(try CGPoint(x: number(), y: number())) }
                }
                var mark = Mark(at: .zero, width: width, color: color, highlight: highlight == 1)
                mark.points = points
                mark.bounds = bounds
                mark.linear = linear == 0 ? nil : linear == 1
                mark.nib = nib == 0 ? nil : (nib == 1 ? .fountain : .flat)
                mark.dash = [nil, .dashed, .dotted, .dashDot][Int(dash)]
                mark.dashPhase = dashPhase
                items.append(.ink(mark))
            }
            guard offset == raw.count else { throw DocumentError.invalidBook }
        }
    }
}

struct NoteIndex: Codable {
    let version: Int
    let revision: UUID
    let id: UUID
    let title: String
    let folder: String?
    let modified: Date
    let hasPDF: Bool
    let isFreeDraw: Bool
    let pages: [UUID]

    init(_ book: Notebook) {
        version = 1
        revision = UUID()
        id = book.id
        title = book.title
        folder = book.folder
        modified = book.modified
        hasPDF = book.hasPDF
        isFreeDraw = book.isFreeDraw
        pages = book.pages.map(\.id)
    }

    fileprivate func validate(_ id: UUID) throws {
        guard version == 1, self.id == id, !pages.isEmpty, Set(pages).count == pages.count,
              !isFreeDraw || (!hasPDF && pages.count == 1) else { throw DocumentError.invalidBook }
    }
}

private extension Photo {
    func replacingBytes(_ bytes: Data) -> Photo {
        Photo(id: id, data: bytes, frame: frame, rotation: rotation, crop: crop, locked: locked)
    }
}

private struct PageRecord: Codable {
    var page: Page
    let count: Int
    var photos: [Photo]

    init(_ page: Page) {
        self.page = page
        count = page.sheet.items.count
        self.page.sheet.items = []
        photos = page.sheet.items.compactMap {
            if case .image(let photo) = $0 { return photo.replacingBytes(Data()) }
            return nil
        }
    }
}

// The cache is only a diff accelerator. A miss or a different on-disk revision
// still produces the same snapshot, including edits that don't change counts.
final class NoteStore {
    private final class Snapshot {
        let revision: UUID
        let pages: [Page]
        init(_ revision: UUID, _ book: Notebook) {
            self.revision = revision
            pages = book.pages
        }
    }
    private let snapshots = NSCache<NSUUID, Snapshot>()

    init() { snapshots.countLimit = 2 }

    private func index(_ db: NoteDatabase, id: UUID) throws -> NoteIndex {
        let index = try JSONDecoder().decode(NoteIndex.self, from: db.get("index"))
        try index.validate(id)
        return index
    }

    func index(at url: URL, id: UUID) throws -> NoteIndex {
        try index(NoteDatabase(url), id: id)
    }

    private func page(_ id: UUID, from db: NoteDatabase, assets: inout [UUID: Data],
                      deferPoints: Bool = false) throws -> Page {
        let key = id.uuidString
        let record = try JSONDecoder().decode(PageRecord.self, from: db.get(key))
        guard record.page.id == id, record.page.sheet.items.isEmpty, record.count >= 0,
              record.photos.count <= record.count else { throw DocumentError.invalidBook }
        let placements = try record.photos.map { photo in
            if let cached = assets[photo.id] { return photo.replacingBytes(cached) }
            let bytes = try db.get("image/" + photo.id.uuidString)
            assets[photo.id] = bytes
            return photo.replacingBytes(bytes)
        }
        var photos = placements[...]
        var deferred: [InkBlock.PointRange]? = deferPoints ? [] : nil
        var items = [Item]()
        items.reserveCapacity(min(record.count, 16384))
        while items.count < record.count {
            let block = try db.get(key + "/" + String(items.count / InkBlock.size))
            try InkBlock.decode(block, count: min(InkBlock.size, record.count - items.count),
                                photos: &photos, into: &items, deferred: &deferred)
        }
        guard photos.isEmpty else { throw DocumentError.invalidBook }
        var page = record.page
        if let deferred, !deferred.isEmpty {
            page.sheet.deferredItems = PageItems.Deferred(count: items.count, photos: placements) {
                for range in deferred { range.expand(in: &items) }
                return items
            }
        } else {
            page.sheet.items = items
        }
        return page
    }

    func cover(at url: URL, id: UUID) throws -> Page {
        let db = try NoteDatabase(url)
        return try db.transaction {
            let header = try index(db, id: id)
            var assets = [UUID: Data]()
            return try page(header.pages[0], from: db, assets: &assets)
        }
    }

    func read(at url: URL, id: UUID) throws -> Notebook {
        let db = try NoteDatabase(url)
        return try db.transaction {
            let header = try index(db, id: id)
            var assets = [UUID: Data]()
            let pages = try header.pages.map {
                try page($0, from: db, assets: &assets, deferPoints: header.pages.count > 1)
            }
            var book = Notebook(pages[0])
            book.pages = pages
            book.id = id
            book.title = header.title
            book.folder = header.folder
            book.modified = header.modified
            book.hasPDF = header.hasPDF
            guard book.isFreeDraw == header.isFreeDraw else { throw DocumentError.invalidBook }
            snapshots.setObject(Snapshot(header.revision, book), forKey: id as NSUUID)
            return book
        }
    }

    func write(_ book: Notebook, at url: URL, create: Bool = false) throws {
        let header = NoteIndex(book)
        try header.validate(book.id)
        let db = try NoteDatabase(url, create: create)
        try db.transaction(write: true) {
            var old = [UUID: Page]()
            if !create {
                let disk = try index(db, id: book.id)
                if let snapshot = snapshots.object(forKey: book.id as NSUUID), snapshot.revision == disk.revision {
                    for page in snapshot.pages { old[page.id] = page }
                }
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            var unused = try db.names()
            func keep(_ key: String, unchanged: Bool, bytes: () throws -> Data) throws {
                if unused.remove(key) == nil || !unchanged { try db.put(key, bytes()) }
            }
            var images = [UUID: Data]()
            func keepImage(_ photo: Photo, unchanged: Bool) throws {
                if let data = images[photo.id] {
                    guard data == photo.data else { throw DocumentError.invalidBook }
                    return
                }
                images[photo.id] = photo.data
                try keep("image/" + photo.id.uuidString, unchanged: unchanged) { photo.data }
            }
            for page in book.pages {
                let key = page.id.uuidString
                let prior = old[page.id]
                let same = prior?.title == page.title && prior?.modified == page.modified && prior?.sheet == page.sheet
                try keep(key, unchanged: same) { try encoder.encode(PageRecord(page)) }
                if same, let pending = page.sheet.deferredItems {
                    for start in stride(from: 0, to: pending.count, by: InkBlock.size) {
                        let name = key + "/" + String(start / InkBlock.size)
                        guard unused.remove(name) != nil else { throw DocumentError.invalidBook }
                    }
                    for photo in pending.photos { try keepImage(photo, unchanged: true) }
                    continue
                }
                let items = page.sheet.items
                let previous = prior?.sheet.items ?? []
                for start in stride(from: 0, to: items.count, by: InkBlock.size) {
                    let end = min(start + InkBlock.size, items.count)
                    let range = start..<end
                    let matches = same || (previous.count >= end && min(start + InkBlock.size, previous.count) == end
                        && items[range] == previous[range])
                    try keep(key + "/" + String(start / InkBlock.size), unchanged: matches) {
                        try InkBlock.encode(items[range])
                    }
                }
                for (i, item) in items.enumerated() {
                    guard case .image(let photo) = item else { continue }
                    var unchanged = false
                    if i < previous.count, case .image(let old) = previous[i] {
                        unchanged = old.id == photo.id && old.data == photo.data
                    }
                    try keepImage(photo, unchanged: unchanged)
                }
            }
            try keep("index", unchanged: false) { try encoder.encode(header) }
            for key in unused { try db.remove(key) }
        }
        snapshots.setObject(Snapshot(header.revision, book), forKey: book.id as NSUUID)
    }
}
