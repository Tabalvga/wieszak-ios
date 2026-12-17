import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Typed, read-only view over one SQLite row.
struct Row {
    let values: [String: Any]

    func has(_ key: String) -> Bool {
        if let value = values[key] {
            return !(value is NSNull)
        }
        return false
    }

    func str(_ key: String) -> String {
        guard let value = values[key], !(value is NSNull) else { return "" }
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    func optStr(_ key: String) -> String? {
        guard has(key) else { return nil }
        return str(key)
    }

    func dbl(_ key: String) -> Double? {
        guard let value = values[key], !(value is NSNull) else { return nil }
        if let number = value as? Double { return number }
        if let number = value as? Int64 { return Double(number) }
        if let number = value as? Int { return Double(number) }
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text) }
        return nil
    }

    func int(_ key: String) -> Int {
        Int(int64(key))
    }

    func int64(_ key: String) -> Int64 {
        guard let value = values[key], !(value is NSNull) else { return 0 }
        if let number = value as? Int64 { return number }
        if let number = value as? Int { return Int64(number) }
        if let number = value as? Double { return Int64(number) }
        if let number = value as? NSNumber { return number.int64Value }
        if let text = value as? String { return Int64(text) ?? 0 }
        return 0
    }

    func bool(_ key: String) -> Bool {
        int64(key) != 0
    }
}

/// Minimal SQLite wrapper (libsqlite3). The app is the only writer, so all calls
/// are short and synchronous on the main actor.
final class SQLiteDB {
    private var handle: OpaquePointer?
    private let queue = DispatchQueue(label: "pl.wieszak.sqlite")
    private(set) var lastErrorMessage: String = ""

    init(path: String) throws {
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(path, &handle, flags, nil) != SQLITE_OK {
            let message = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "nieznany błąd"
            if let handle = handle { sqlite3_close(handle) }
            handle = nil
            throw NSError(domain: "WieszakSQLite", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Nie można otworzyć bazy: \(message)"])
        }
        sqlite3_busy_timeout(handle, 20000)
        exec("PRAGMA journal_mode=WAL;")
        exec("PRAGMA synchronous=NORMAL;")
    }

    deinit {
        if let handle = handle { sqlite3_close(handle) }
    }

    func exec(_ sql: String) {
        queue.sync {
            if sqlite3_exec(handle, sql, nil, nil, nil) != SQLITE_OK {
                lastErrorMessage = handle.map { String(cString: sqlite3_errmsg($0)) } ?? ""
            }
        }
    }

    @discardableResult
    func run(_ sql: String, _ params: [Any?] = []) -> Bool {
        queue.sync {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
                lastErrorMessage = handle.map { String(cString: sqlite3_errmsg($0)) } ?? ""
                return false
            }
            defer { sqlite3_finalize(statement) }
            bind(statement, params)
            if sqlite3_step(statement) != SQLITE_DONE {
                lastErrorMessage = handle.map { String(cString: sqlite3_errmsg($0)) } ?? ""
                return false
            }
            return true
        }
    }

    func query(_ sql: String, _ params: [Any?] = []) -> [Row] {
        queue.sync {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
                lastErrorMessage = handle.map { String(cString: sqlite3_errmsg($0)) } ?? ""
                return []
            }
            defer { sqlite3_finalize(statement) }
            bind(statement, params)
            var rows: [Row] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                let count = sqlite3_column_count(statement)
                var values: [String: Any] = [:]
                for index in 0..<count {
                    let name = String(cString: sqlite3_column_name(statement, index))
                    switch sqlite3_column_type(statement, index) {
                    case SQLITE_INTEGER:
                        values[name] = sqlite3_column_int64(statement, index)
                    case SQLITE_FLOAT:
                        values[name] = sqlite3_column_double(statement, index)
                    case SQLITE_TEXT:
                        if let text = sqlite3_column_text(statement, index) {
                            values[name] = String(cString: text)
                        }
                    case SQLITE_NULL:
                        values[name] = NSNull()
                    default:
                        if let blob = sqlite3_column_blob(statement, index) {
                            let size = Int(sqlite3_column_bytes(statement, index))
                            values[name] = Data(bytes: blob, count: size)
                        }
                    }
                }
                rows.append(Row(values: values))
            }
            return rows
        }
    }

    private func bind(_ statement: OpaquePointer?, _ params: [Any?]) {
        guard let statement = statement else { return }
        for (offset, rawValue) in params.enumerated() {
            let index = Int32(offset + 1)
            guard let value = rawValue, !(value is NSNull) else {
                sqlite3_bind_null(statement, index)
                continue
            }
            switch value {
            case let text as String:
                sqlite3_bind_text(statement, index, text, -1, SQLITE_TRANSIENT)
            case let flag as Bool:
                sqlite3_bind_int64(statement, index, flag ? 1 : 0)
            case let number as Int:
                sqlite3_bind_int64(statement, index, Int64(number))
            case let number as Int64:
                sqlite3_bind_int64(statement, index, number)
            case let number as Double:
                sqlite3_bind_double(statement, index, number)
            case let number as NSNumber:
                sqlite3_bind_double(statement, index, number.doubleValue)
            default:
                sqlite3_bind_text(statement, index, "\(value)", -1, SQLITE_TRANSIENT)
            }
        }
    }
}
