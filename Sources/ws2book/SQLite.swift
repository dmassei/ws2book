import Foundation
import SQLite3

/// Envoltorio mínimo sobre SQLite3 del sistema (sin dependencias externas).
final class SQLiteDB {
    enum DBError: Error, CustomStringConvertible {
        case open(String), prepare(String), step(String)
        var description: String {
            switch self {
            case .open(let m): return "sqlite open: \(m)"
            case .prepare(let m): return "sqlite prepare: \(m)"
            case .step(let m): return "sqlite step: \(m)"
            }
        }
    }

    private var handle: OpaquePointer?

    /// Abre una base. `readOnly` usa el flag SQLITE_OPEN_READONLY (sin checkpoint ni escritura).
    init(path: String, readOnly: Bool) throws {
        let flags = readOnly
            ? SQLITE_OPEN_READONLY
            : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        // `uri = true` para poder pasar file:...?mode=ro si hiciera falta.
        if sqlite3_open_v2(path, &handle, flags | SQLITE_OPEN_URI, nil) != SQLITE_OK {
            let msg = String(cString: sqlite3_errmsg(handle))
            sqlite3_close(handle)
            throw DBError.open(msg)
        }
    }

    deinit { if handle != nil { sqlite3_close(handle) } }

    /// Ejecuta SQL sin resultados (DDL, pragmas).
    func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(handle, sql, nil, nil, &err) != SQLITE_OK {
            let msg = err.map { String(cString: $0) } ?? "desconocido"
            sqlite3_free(err)
            throw DBError.step(msg)
        }
    }

    /// Prepara una sentencia y devuelve un objeto Statement para bindear/iterar.
    func prepare(_ sql: String) throws -> Statement {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) != SQLITE_OK {
            throw DBError.prepare(String(cString: sqlite3_errmsg(handle)))
        }
        return Statement(stmt: stmt!, db: handle!)
    }

    /// Itera filas de una consulta, llamando `row` por cada una.
    func query(_ sql: String, bind: [SQLiteValue] = [], row: (Statement) -> Void) throws {
        let st = try prepare(sql)
        defer { st.finalize() }
        st.bindAll(bind)
        while try st.step() { row(st) }
    }

    /// Devuelve todas las filas como diccionarios columna->valor (para serializar a JSON).
    func rows(_ sql: String, bind: [SQLiteValue] = []) throws -> [[String: Any]] {
        var out: [[String: Any]] = []
        try query(sql, bind: bind) { st in
            var dict: [String: Any] = [:]
            for i in 0..<st.columnCount {
                dict[st.columnName(i)] = st.value(i)
            }
            out.append(dict)
        }
        return out
    }
}

/// Valores bindables.
enum SQLiteValue {
    case text(String), int(Int64), double(Double), null
}

/// Sentencia preparada.
final class Statement {
    private let stmt: OpaquePointer
    private let db: OpaquePointer
    private static let TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(stmt: OpaquePointer, db: OpaquePointer) { self.stmt = stmt; self.db = db }

    func bindAll(_ values: [SQLiteValue]) {
        for (i, v) in values.enumerated() {
            let idx = Int32(i + 1)
            switch v {
            case .text(let s): sqlite3_bind_text(stmt, idx, s, -1, Statement.TRANSIENT)
            case .int(let n): sqlite3_bind_int64(stmt, idx, n)
            case .double(let d): sqlite3_bind_double(stmt, idx, d)
            case .null: sqlite3_bind_null(stmt, idx)
            }
        }
    }

    /// Avanza una fila. Devuelve true si hay fila, false al terminar.
    @discardableResult
    func step() throws -> Bool {
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_ROW { return true }
        if rc == SQLITE_DONE { return false }
        throw SQLiteDB.DBError.step(String(cString: sqlite3_errmsg(db)))
    }

    func int(_ col: Int32) -> Int64 { sqlite3_column_int64(stmt, col) }
    func double(_ col: Int32) -> Double { sqlite3_column_double(stmt, col) }
    func text(_ col: Int32) -> String? {
        guard let c = sqlite3_column_text(stmt, col) else { return nil }
        return String(cString: c)
    }

    var columnCount: Int32 { sqlite3_column_count(stmt) }
    func columnName(_ col: Int32) -> String { String(cString: sqlite3_column_name(stmt, col)) }

    /// Valor de la columna según su tipo dinámico (para armar diccionarios JSON).
    func value(_ col: Int32) -> Any {
        switch sqlite3_column_type(stmt, col) {
        case SQLITE_INTEGER: return int(col)
        case SQLITE_FLOAT: return double(col)
        case SQLITE_NULL: return NSNull()
        default: return text(col) ?? NSNull()
        }
    }

    func finalize() { sqlite3_finalize(stmt) }
}
