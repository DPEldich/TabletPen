import AppKit
import SQLite3

func check(_ result: @autoclosure () throws -> Bool, _ name: String) rethrows {
    let ok = try result()
    precondition(ok, name)
    print("✓ " + name)
}

let fm = FileManager.default
let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? fm.removeItem(at: dir) }
let library = try Library(directory: dir)
let encoder = JSONEncoder()
var book = Notebook(Page(title: "Ghi chú cũ"))
let image = Photo(id: UUID(), data: Data(repeating: 83, count: 400_000), frame: CGRect(x: 1, y: 2, width: 30, height: 50))
var stroke = Mark(at: CGPoint(x: -5.5, y: .pi), width: 2, color: 0x112233, highlight: false)
stroke.append(CGPoint(x: 1.0/3, y: 450))
book.pages[0].sheet.items = [.image(image)] + Array(repeating: .ink(stroke), count: 257)
book.insert(after: 0, copy: true)
let old = dir.appendingPathComponent(book.id.uuidString + ".json")
let original = try encoder.encode(book)
try original.write(to: old)
let package = library.info(book).url
let database = package.appendingPathComponent("note.sqlite")
let entry = library.catalog([old]) { _ in fatalError() }[0]
let oldBook = try library.read(entry)
try check(oldBook.pages[1].sheet == book.pages[1].sheet && Data(contentsOf: old) == original &&
          !fm.fileExists(atPath: database.path), "Read-only access preserves JSON and does not start migration")
var invalid = book
invalid.pages[1].sheet.items.append(.ink(Mark(at: .zero, width: .nan, color: 0, highlight: false)))
try check((try? library.save(invalid)) == nil && Data(contentsOf: old) == original &&
          !fm.fileExists(atPath: package.path), "Failed migration leaves the original and no visible partial package")
book.pages[0].sheet.items.append(.ink(stroke))
try library.save(book)
try check(Data(contentsOf: package.appendingPathComponent("original.json")) == original &&
          library.read(entry).pages[0].sheet == book.pages[0].sheet, "Archived original and pre-migration browser row")
try original.write(to: old)
try check(library.load().count == 1 && library.read(old).pages[0].sheet == book.pages[0].sheet,
          "Interrupted archival does not resurrect the legacy note")
try fm.removeItem(at: old)

var multi = try library.read(entry)
let untouched = multi.pages[1].sheet.deferredItems
multi.pages[0].sheet.items.append(.ink(stroke))
try library.save(multi)
check(untouched?.isPending == true, "Saving one page leaves the other page's points packed")
let copy = multi.pages[1].sheet
multi.pages[1].sheet.items.removeLast()
check(copy == book.pages[1].sheet && multi.pages[1].sheet != copy && untouched?.isPending == false,
      "Deferred point expansion preserves exact coordinates and copy-on-write")
try library.save(book)

let single = Page(title: "Ghi chú 1.0")
let renamed = dir.appendingPathComponent("Ghi chú.json")
let pageJSON = try encoder.encode(single)
try pageJSON.write(to: renamed)
let row = library.catalog([renamed]) { _ in fatalError() }[0]
var migrated = try library.read(row)
migrated.pages[0].sheet.items = [.ink(stroke)]
try library.save(migrated)
try check(!fm.fileExists(atPath: renamed.path) && library.cover(row).sheet == migrated.pages[0].sheet &&
          Data(contentsOf: library.info(migrated).url.appendingPathComponent("original.json")) == pageJSON,
          "Renamed v1 page migrates with its original data and browser identity")

func sql(_ query: String) throws {
    var handle: OpaquePointer?
    guard sqlite3_open_v2(database.path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
        throw DocumentError.invalidBook
    }
    defer { sqlite3_close(handle) }
    guard sqlite3_exec(handle, query, nil, nil, nil) == SQLITE_OK else {
        fatalError(String(cString: sqlite3_errmsg(handle)))
    }
}

let first = book.pages[0].id.uuidString
let second = book.pages[1].id.uuidString
try sql("""
    CREATE TRIGGER immutable BEFORE UPDATE ON objects
    WHEN OLD.name NOT IN ('index', '\(first)', '\(first)/2')
    BEGIN SELECT RAISE(ABORT,'unrelated write'); END;
    CREATE TRIGGER abort_commit BEFORE UPDATE ON objects WHEN OLD.name='index'
    BEGIN SELECT RAISE(ABORT,'forced failure'); END;
    """)
var changed = book
changed.pages[0].sheet.items.append(.ink(stroke))
try check((try? library.save(changed)) == nil && Library(directory: dir).read(entry).pages[0].sheet == book.pages[0].sheet,
          "Abort after writing a block rolls back page data and index")
try sql("DROP TRIGGER abort_commit")
try library.save(changed)
try check(Library(directory: dir).read(entry).pages[0].sheet == changed.pages[0].sheet,
          "Retry writes only the modified tail and metadata")
try sql("DROP TRIGGER immutable")
var conflict = changed
conflict.pages[1].sheet.items[0] = .image(Photo(id: image.id, data: Data([99]), frame: image.frame))
try check((try? library.save(conflict)) == nil && Library(directory: dir).read(entry).pages[1].sheet == changed.pages[1].sheet,
          "Conflicting bytes for a shared photo roll back without losing the original")
let other = try Library(directory: dir)
var concurrent = changed
concurrent.pages[1].sheet.items.removeAll()
try other.save(concurrent)
try library.save(changed)
try check(other.read(entry).pages[1].sheet == changed.pages[1].sheet, "Stale diff cache cannot skip restoring removed blocks")
try sql("UPDATE objects SET body=x'00' WHERE name='\(second)/0'")
try check(library.cover(entry).sheet == changed.pages[0].sheet && (try? library.read(entry)) == nil,
          "Cover skips damaged later pages and full read refuses corrupt ink")

let source = dir.appendingPathComponent("input.pdf")
try Renderer().export(Sheet(), to: source)
let legacyPDF = try library.importPDF(source, title: "PDF")
let pdf = library.info(legacyPDF).url
let bytes = try encoder.encode(legacyPDF)
try bytes.write(to: pdf.appendingPathComponent("note.json"))
try fm.removeItem(at: pdf.appendingPathComponent("note.sqlite"))
var pdfBook = try library.read(pdf)
pdfBook.pages[0].sheet.items.append(.ink(stroke))
try library.save(pdfBook)
let restored = try Library(directory: dir).read(pdf)
try check(restored.source?.numberOfPages == 1 && restored.pages[0].sheet == pdfBook.pages[0].sheet &&
          Data(contentsOf: pdf.appendingPathComponent("original.json")) == bytes, "Legacy PDF keeps its source and annotations")
