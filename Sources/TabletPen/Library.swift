import AppKit

struct Notebook: Codable {
    var id: UUID
    var title: String
    var folder: String?
    var modified: Date
    var pages: [Page]
    var hasPDF: Bool
    var source: CGPDFDocument?
    // v1 single-page files could be named independently of the page UUID.
    fileprivate var legacyName: String?

    enum CodingKeys: String, CodingKey { case id, title, folder, modified, pages, hasPDF }

    init(_ first: Page) {
        id = first.id
        title = first.title
        modified = first.modified
        pages = [first]
        hasPDF = false
    }

    static func freeDraw(title: String) -> Notebook {
        var page = Page(title: title)
        page.sheet.freeDrawBounds = CGRect(origin: .zero, size: Sheet.freeDrawUnit)
        return Notebook(page)
    }

    var isFreeDraw: Bool { pages.first?.sheet.isFreeDraw == true }

    mutating func insert(after index: Int, copy: Bool = false) {
        guard !isFreeDraw else { return }
        var page = copy ? pages[index] : Page(title: "", paper: pages[index].sheet.paper)
        if !copy {
            let source = pages[index].sheet
            page.sheet.setLayout(source.paperFormat, landscape: source.isLandscape)
        }
        page.sheet.paperColor = pages[index].sheet.paperColor
        page.sheet.gridStyle = pages[index].sheet.gridStyle
        page.sheet.lineStyle = pages[index].sheet.lineStyle
        page.id = UUID()
        pages.insert(page, at: index + 1)
    }

    mutating func remove(at index: Int) {
        guard pages.count > 1 else { return }
        pages.remove(at: index)
    }
}

enum PaperBatch {
    case apply(PaperChange)
    case undo(UUID)
    case redo(UUID)
}

extension Notebook {
    // One pass over the page metadata. Copy-on-write keeps unchanged stroke
    // arrays shared with history. Only an explicit layout edit can resize ink.
    mutating func editPaper(_ action: PaperBatch, from index: Int, histories: inout [UUID: History]) -> Bool {
        guard pages.indices.contains(index), pages[index].sheet.background == nil else { return false }
        var changed = false
        switch action {
        case .apply(let change):
            let batch = UUID()
            let anchor = pages[index].id
            for i in pages.indices where pages[i].sheet.background == nil {
                let old = pages[i].sheet
                var next = old
                change.apply(to: &next)
                guard next != old else { continue }
                histories[pages[i].id, default: History()].record(old, batch: batch)
                pages[i].sheet = next
                changed = true
            }
            // Re-selecting the current style can still change other pages.
            if changed && histories[anchor]?.undoBatch != batch {
                histories[anchor, default: History()].record(pages[index].sheet, batch: batch)
            }
        case .undo(let batch), .redo(let batch):
            // Follow page identities through reordering. Never replace newer
            // handwriting on a page with an older paper snapshot.
            for i in pages.indices {
                let id = pages[i].id
                if case .undo = action {
                    guard histories[id]?.undoBatch == batch else { continue }
                    pages[i].sheet = histories[id, default: History()].undo(pages[i].sheet)
                } else {
                    guard histories[id]?.redoBatch == batch else { continue }
                    pages[i].sheet = histories[id, default: History()].redo(pages[i].sheet)
                }
                changed = true
            }
        }
        return changed
    }
}

enum DocumentError: LocalizedError {
    case invalidPDF, lockedPDF, missingSource, invalidBook, exportFailed
    var errorDescription: String? {
        switch self {
        case .invalidPDF: return "Không đọc được các trang của tệp PDF."
        case .lockedPDF: return "PDF có mật khẩu. Hãy nhập một bản PDF đã mở khóa."
        case .missingSource: return "Không tìm thấy bản PDF trong thư viện. Hãy khôi phục tệp source.pdf từ bản sao lưu."
        case .invalidBook: return "Không đọc được tệp ghi chú."
        case .exportFailed: return "Không thể xuất đầy đủ các trang PDF."
        }
    }
}

// Browser rows carry no ink, image data or live PDF handles. Older files
// still supply their count from the JSON array header.
struct BookInfo {
    let id: UUID
    let title: String
    let folder: String?
    let modified: Date
    let pageCount: Int
    let hasPDF: Bool
    let isFreeDraw: Bool
    let url: URL

    init(_ book: Notebook, url: URL) {
        id = book.id
        title = book.title
        folder = book.folder
        modified = book.modified
        pageCount = book.pages.count
        hasPDF = book.hasPDF
        isFreeDraw = book.isFreeDraw
        self.url = url
    }

    init(_ index: NoteIndex, url: URL) {
        id = index.id
        title = index.title
        folder = index.folder
        modified = index.modified
        pageCount = index.pages.count
        hasPDF = index.hasPDF
        isFreeDraw = index.isFreeDraw
        self.url = url
    }

    private struct Header: Decodable {
        struct Style: Decodable { let freeDrawBounds: CGRect? }
        struct First: Decodable { let sheet: Style }
        let id: UUID
        let title: String
        let folder: String?
        let modified: Date
        let pageCount: Int
        let legacy: Bool
        let hasPDF: Bool
        let isFreeDraw: Bool

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: Notebook.CodingKeys.self)
            id = try values.decode(UUID.self, forKey: .id)
            title = try values.decode(String.self, forKey: .title)
            folder = try values.decodeIfPresent(String.self, forKey: .folder)
            modified = try values.decode(Date.self, forKey: .modified)
            legacy = !values.contains(.pages)
            if !legacy {
                var pages = try values.nestedUnkeyedContainer(forKey: .pages)
                guard let count = pages.count, count > 0 else { throw DocumentError.invalidBook }
                pageCount = count
                hasPDF = try values.decode(Bool.self, forKey: .hasPDF)
                isFreeDraw = try pages.decode(First.self).sheet.freeDrawBounds != nil
            } else {
                pageCount = 1
                hasPDF = false
                isFreeDraw = try First(from: decoder).sheet.freeDrawBounds != nil
            }
        }
    }

    init(data: Data, url: URL) throws {
        let info = try JSONDecoder().decode(Header.self, from: data)
        guard info.legacy || info.id.uuidString == url.deletingPathExtension().lastPathComponent,
              info.hasPDF == (url.pathExtension == "tabletpen"),
              !info.isFreeDraw || (info.pageCount == 1 && !info.hasPDF) else {
            throw DocumentError.invalidBook
        }
        id = info.id
        title = info.title
        folder = info.folder
        modified = info.modified
        pageCount = info.pageCount
        hasPDF = info.hasPDF
        isFreeDraw = info.isFreeDraw
        self.url = url
    }
}

final class CachedNotebook {
    let book: Notebook
    init(_ book: Notebook) { self.book = book }
}

struct Library {
    let directory: URL
    private let fm = FileManager.default
    private let store = NoteStore()

    init(directory: URL) throws {
        self.directory = directory
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func location(_ book: Notebook) -> URL {
        directory.appendingPathComponent(book.id.uuidString + ".tabletpen")
    }

    private func existingLocation(_ book: Notebook) -> URL {
        let package = location(book)
        if let name = book.legacyName, !fm.fileExists(atPath: package.path) {
            return directory.appendingPathComponent(name)
        }
        return package
    }

    func info(_ book: Notebook) -> BookInfo { BookInfo(book, url: existingLocation(book)) }

    // A browser row or queued request can outlive the first save of a legacy
    // file. Resolve both spellings without replacing the caller's identity.
    private func resolve(_ url: URL) -> URL {
        let base = url.deletingPathExtension()
        let package = base.appendingPathExtension("tabletpen")
        if fm.fileExists(atPath: package.path) { return package }
        return base.appendingPathExtension("json")
    }

    private func database(_ url: URL) -> URL? {
        guard url.pathExtension == "tabletpen" else { return nil }
        let db = url.appendingPathComponent("note.sqlite")
        return fm.fileExists(atPath: db.path) ? db : nil
    }

    private func identity(_ url: URL) throws -> UUID {
        guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else {
            throw DocumentError.invalidBook
        }
        return id
    }

    private func header(_ input: URL) throws -> BookInfo {
        let url = resolve(input)
        if let db = database(url) {
            return try BookInfo(store.index(at: db, id: identity(url)), url: url)
        }
        return try BookInfo(data: Data(contentsOf: metadata(url), options: .mappedIfSafe), url: url)
    }

    func catalog(_ urls: [URL], onError: (URL) -> Void) -> [BookInfo] {
        var entries: [BookInfo] = []
        for url in urls {
            do {
                let info = try autoreleasepool {
                    try header(url)
                }
                entries.append(info)
            } catch { onError(url) }
        }
        return entries.sorted { $0.modified > $1.modified }
    }

    private func resolve(_ info: BookInfo) -> URL {
        let package = directory.appendingPathComponent(info.id.uuidString + ".tabletpen")
        return fm.fileExists(atPath: package.path) ? package : resolve(info.url)
    }

    func read(_ info: BookInfo) throws -> Notebook {
        let book = try read(resolve(info))
        guard book.id == info.id else { throw DocumentError.invalidBook }
        return book
    }

    // The browser needs the cover only. Skip the remaining pages entirely.
    func cover(_ info: BookInfo) throws -> Page {
        struct Cover: Decodable {
            let page: Page
            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: Notebook.CodingKeys.self)
                if values.contains(.pages) {
                    var pages = try values.nestedUnkeyedContainer(forKey: .pages)
                    page = try pages.decode(Page.self)
                } else { page = try Page(from: decoder) }
            }
        }
        let url = resolve(info)
        if let db = database(url) { return try store.cover(at: db, id: info.id) }
        let data = try Data(contentsOf: metadata(url), options: .mappedIfSafe)
        return try JSONDecoder().decode(Cover.self, from: data).page
    }

    func pdfURL(for book: Notebook) -> URL {
        location(book).appendingPathComponent("source.pdf")
    }

    private func metadata(_ location: URL) -> URL {
        location.pathExtension == "tabletpen" ? location.appendingPathComponent("note.json") : location
    }

    // Inspect the root keys in one decoder pass, including legacy single-page files.
    private enum StoredNote: Decodable {
        case current(Notebook)
        case legacy(Page)
        init(from decoder: Decoder) throws {
            let keys = try decoder.container(keyedBy: Notebook.CodingKeys.self)
            if keys.contains(.pages) {
                self = .current(try Notebook(from: decoder))
            } else {
                self = .legacy(try Page(from: decoder))
            }
        }
    }

    func read(_ input: URL) throws -> Notebook {
        let url = resolve(input)
        var book: Notebook
        if let db = database(url) {
            book = try store.read(at: db, id: identity(url))
        } else {
            let data = try Data(contentsOf: metadata(url), options: .mappedIfSafe)
            switch try JSONDecoder().decode(StoredNote.self, from: data) {
            case .legacy(let page):
                book = Notebook(page)
                if url.deletingPathExtension().lastPathComponent != page.id.uuidString {
                    book.legacyName = url.lastPathComponent
                }
            case .current(let note):
                guard try identity(url) == note.id else { throw DocumentError.invalidBook }
                book = note
            }
            guard book.hasPDF == (url.pathExtension == "tabletpen") else { throw DocumentError.invalidBook }
        }
        guard !book.pages.isEmpty else { throw DocumentError.invalidBook }
        if book.hasPDF {
            guard let source = CGPDFDocument(url.appendingPathComponent("source.pdf") as CFURL),
                  source.isUnlocked else { throw DocumentError.missingSource }
            book.source = source
        }
        for page in book.pages {
            if let rect = page.sheet.freeDrawBounds {
                guard book.pages.count == 1, !book.hasPDF, page.sheet.background == nil,
                      rect.contains(CGRect(origin: .zero, size: Sheet.freeDrawUnit)),
                      rect.width.isFinite, rect.height.isFinite else { throw DocumentError.invalidBook }
            }
            if let back = page.sheet.background {
                guard back.size.width > 0, back.size.height > 0, back.number > 0,
                      let source = book.source, back.number <= source.numberOfPages else {
                    throw DocumentError.invalidBook
                }
            }
        }
        return book
    }

    private func files() throws -> [URL] {
        let urls = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        // If interrupted after publication but before moving the old JSON
        // into its package, enumerate the committed notebook exactly once.
        let packages = Set(urls.filter { $0.pathExtension == "tabletpen" }.map { $0.deletingPathExtension().lastPathComponent })
        return urls.filter {
            $0.pathExtension == "tabletpen" ||
            ($0.pathExtension == "json" && !packages.contains($0.deletingPathExtension().lastPathComponent))
        }
    }

    struct Opening {
        let book: Notebook
        let remaining: [URL]
        let unreadable: [String]
    }

    // A normal launch needs only the last notebook. Avoid decoding every pen
    // point and opening every source PDF just to get back to the active page.
    func openLast(bookID: UUID?, pageID: UUID?, format: PaperFormat) throws -> Opening {
        var urls = try files()
        var unreadable: [String] = []
        for id in [bookID, pageID].compactMap({ $0 }) {
            guard let i = urls.firstIndex(where: { $0.deletingPathExtension().lastPathComponent == id.uuidString })
            else { continue }
            let url = urls.remove(at: i)
            do {
                let book = try read(url)
                return Opening(book: book, remaining: urls, unreadable: unreadable)
            } catch { unreadable.append(url.lastPathComponent) }
        }
        // After migration or deletion, sort by saved dates without building
        // the strokes, images and PDF documents of every other notebook.
        if urls.count > 1 {
            var dated: [(URL, Date)] = []
            for url in urls {
                do {
                    let date = try autoreleasepool {
                        try header(url).modified
                    }
                    dated.append((url, date))
                } catch { unreadable.append(url.lastPathComponent) }
            }
            urls = dated.sorted { $0.1 < $1.1 }.map { $0.0 }
        }
        while let url = urls.popLast() {
            do {
                return try Opening(book: read(url), remaining: urls, unreadable: unreadable)
            } catch { unreadable.append(url.lastPathComponent) }
        }
        let first = Notebook(Page(title: "Ghi chú 1", format: format))
        try save(first)
        return Opening(book: first, remaining: [], unreadable: unreadable)
    }

    func load(onError: ((URL, Error) -> Void)? = nil) throws -> [Notebook] {
        try load(files(), onError: onError)
    }

    func load(_ urls: [URL], onError: ((URL, Error) -> Void)? = nil) throws -> [Notebook] {
        var books: [Notebook] = []
        for url in urls {
            do { books.append(try autoreleasepool { try read(url) }) }
            catch {
                if let onError { onError(url, error) } else { throw error }
            }
        }
        return books.sorted { $0.modified > $1.modified }
    }

    func save(_ book: Notebook) throws {
        let package = location(book)
        if let db = database(package) {
            try store.write(book, at: db)
            return
        }
        let original = existingLocation(book)
        let old = metadata(resolve(original))
        let migrating = fm.fileExists(atPath: old.path)
        if migrating {
            guard try read(original).id == book.id else { throw DocumentError.invalidBook }
        }
        if book.hasPDF {
            guard migrating else { throw DocumentError.missingSource }
            let stage = package.appendingPathComponent(".import-" + UUID().uuidString)
            defer { try? fm.removeItem(at: stage) }
            try stageDatabase(book, at: stage, verify: true)
            try fm.moveItem(at: stage, to: package.appendingPathComponent("note.sqlite"))
        } else {
            try publish(book, source: nil, verify: migrating)
        }
        // Only archive the original after the verified database is visible.
        // A failed move leaves the original intact; the database takes priority.
        if migrating { try? fm.moveItem(at: old, to: package.appendingPathComponent("original.json")) }
    }

    private func stageDatabase(_ book: Notebook, at db: URL, verify: Bool) throws {
        try store.write(book, at: db, create: true)
        guard verify else { return }
        let check = try store.read(at: db, id: book.id)
        guard check.title == book.title, check.folder == book.folder, check.hasPDF == book.hasPDF,
              check.pages.count == book.pages.count,
              zip(check.pages, book.pages).allSatisfy({ a, b in
                  a.id == b.id && a.title == b.title && a.sheet == b.sheet
              }) else { throw DocumentError.invalidBook }
    }

    private func publish(_ book: Notebook, source: URL?, verify: Bool = false) throws {
        let temp = directory.appendingPathComponent(".import-" + UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: temp) }
        if let source { try fm.copyItem(at: source, to: temp.appendingPathComponent("source.pdf")) }
        try stageDatabase(book, at: temp.appendingPathComponent("note.sqlite"), verify: verify)
        try fm.moveItem(at: temp, to: location(book))
    }

    private func create(_ book: Notebook, source: URL) throws -> Notebook {
        try publish(book, source: source)
        return try read(location(book))
    }

    func importPDF(_ url: URL, title: String) throws -> Notebook {
        guard let pdf = CGPDFDocument(url as CFURL) else { throw DocumentError.invalidPDF }
        guard pdf.isUnlocked else { throw DocumentError.lockedPDF }
        guard pdf.numberOfPages > 0 else { throw DocumentError.invalidPDF }
        var book = Notebook(Page(title: title))
        book.hasPDF = true
        book.pages = try (1...pdf.numberOfPages).map { number in
            guard let page = pdf.page(at: number) else { throw DocumentError.invalidPDF }
            let box = page.getBoxRect(.cropBox).intersection(page.getBoxRect(.mediaBox))
            guard !box.isEmpty, !box.isInfinite else { throw DocumentError.invalidPDF }
            let rotated = page.rotationAngle % 180 != 0
            let size = rotated ? CGSize(width: box.height, height: box.width) : box.size
            var result = Page(title: "", paper: .blank)
            result.sheet.background = PDFBackground(number: number, size: size)
            return result
        }
        return try create(book, source: url)
    }

    func duplicate(_ original: Notebook, title: String) throws -> Notebook {
        var book = original
        book.id = UUID()
        book.legacyName = nil
        book.title = title
        book.modified = Date()
        for i in book.pages.indices { book.pages[i].id = UUID() }
        if book.hasPDF { return try create(book, source: location(original).appendingPathComponent("source.pdf")) }
        try save(book)
        return book
    }

    func trash(_ book: Notebook) throws {
        let url = resolve(existingLocation(book))
        if database(url) != nil {
            let legacy = url.deletingPathExtension().appendingPathExtension("json")
            if fm.fileExists(atPath: legacy.path) {
                try fm.moveItem(at: legacy, to: url.appendingPathComponent("original.json"))
            }
        }
        try fm.trashItem(at: url, resultingItemURL: nil)
    }
}

// Notebook, Sheet and Mark have value semantics. Only the Codable snapshot is
// written here, never the PDF drawing context or a mutable Canvas.
final class NotebookWriter {
    private let queue = DispatchQueue(label: "TabletPen.autosave", qos: .utility)
    private var saved: UUID? // accessed only on queue

    private func write(_ book: Notebook, to library: Library, revision: UUID) throws {
        if saved != revision {
            try library.save(book)
            saved = revision
        }
    }

    func submit(_ book: Notebook, to library: Library, revision: UUID, final: Bool = false,
                completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async(qos: final ? .userInitiated : .utility) {
            let result = Result { try self.write(book, to: library, revision: revision) }
            DispatchQueue.main.async { completion(result) }
        }
    }

    // Before closing or replacing a document, finish any older write first.
    // If the queued write already saved this revision, avoid a second encode.
    func flush(_ book: Notebook, to library: Library, revision: UUID) throws {
        try queue.sync { try write(book, to: library, revision: revision) }
    }
}
