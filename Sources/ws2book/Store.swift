import Foundation

/// Base propia (fuera de la carpeta de WhatsApp).
/// Guarda SOLO lo importante (decisión del 2026-12-07), en texto.
/// El cursor de procesamiento se guarda aparte del contenido para que la
/// detección incremental sea sólida aunque no guardemos todos los mensajes.
final class Store {
    private let db: SQLiteDB

    init(path: URL = Paths.ownDB) throws {
        self.db = try SQLiteDB(path: path.path, readOnly: false)
        try migrate()
    }

    private func migrate() throws {
        try db.exec("""
        PRAGMA journal_mode = WAL;
        PRAGMA foreign_keys = ON;

        -- Estado de ingesta: cursor (último Z_PK procesado) y otros valores.
        CREATE TABLE IF NOT EXISTS ingest_state (
            key   TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );

        -- Mensajes importantes (los que pasaron el filtro). Idempotente por stanza_id.
        CREATE TABLE IF NOT EXISTS messages (
            id              INTEGER PRIMARY KEY AUTOINCREMENT,
            stanza_id       TEXT NOT NULL UNIQUE,
            source_pk       INTEGER NOT NULL,
            date            TEXT NOT NULL,           -- ISO-8601
            chat            TEXT NOT NULL,
            is_group        INTEGER NOT NULL,
            sender          TEXT,
            is_mine         INTEGER NOT NULL,
            type            INTEGER NOT NULL,
            text            TEXT,                    -- texto del mensaje u OCR
            media_path      TEXT,
            ocr_text        TEXT,                    -- texto extraído de imagen (si aplica)
            extracted       INTEGER NOT NULL DEFAULT 0,  -- ya pasó por el extractor LLM
            created_at      TEXT NOT NULL DEFAULT (datetime('now'))
        );
        CREATE INDEX IF NOT EXISTS idx_messages_extracted ON messages(extracted);
        CREATE INDEX IF NOT EXISTS idx_messages_date ON messages(date);
        CREATE INDEX IF NOT EXISTS idx_messages_chat ON messages(chat);

        -- Eventos estructurados extraídos (fase de inteligencia).
        CREATE TABLE IF NOT EXISTS events (
            id          INTEGER PRIMARY KEY AUTOINCREMENT,
            message_id  INTEGER NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
            title       TEXT,
            starts_at   TEXT,
            ends_at     TEXT,
            location    TEXT,
            confidence  REAL,
            source      TEXT,                        -- 'heuristica' | 'llm'
            approved          INTEGER NOT NULL DEFAULT 0,  -- aprobado para la agenda
            added_to_calendar INTEGER NOT NULL DEFAULT 0,  -- ya agregado al Calendario
            dismissed         INTEGER NOT NULL DEFAULT 0,  -- descartado por el usuario
            created_at  TEXT NOT NULL DEFAULT (datetime('now'))
        );
        CREATE INDEX IF NOT EXISTS idx_events_starts ON events(starts_at);
        """)
        // Migración idempotente para bases ya creadas (ignora "duplicate column").
        try? db.exec("ALTER TABLE events ADD COLUMN approved INTEGER NOT NULL DEFAULT 0;")
        try? db.exec("ALTER TABLE events ADD COLUMN added_to_calendar INTEGER NOT NULL DEFAULT 0;")
        try? db.exec("ALTER TABLE events ADD COLUMN dismissed INTEGER NOT NULL DEFAULT 0;")
        repairInflatedYearsOnce()
    }

    /// Reparación única: eventos ya guardados con el año inflado por el LLM
    /// (p. ej. evento ~un año después del mensaje). Se corre una sola vez por base
    /// (flag en ingest_state); los eventos nuevos ya se corrigen al extraer.
    private func repairInflatedYearsOnce() {
        var done = false
        try? db.query("SELECT value FROM ingest_state WHERE key='repair_years_v1';") { _ in done = true }
        if done { return }

        struct Row { let id: Int64; let s: String; let e: String?; let msg: String }
        var rows: [Row] = []
        try? db.query("""
        SELECT e.id, e.starts_at, e.ends_at, m.date
        FROM events e JOIN messages m ON e.message_id = m.id
        WHERE e.starts_at IS NOT NULL AND e.starts_at <> '';
        """) { r in
            rows.append(Row(id: r.int(0), s: r.text(1) ?? "", e: r.text(2), msg: r.text(3) ?? ""))
        }

        for row in rows {
            guard let msgDate = EventDate.parse(row.msg) else { continue }
            let (ns, ne) = EventDate.correctYear(startISO: row.s, endISO: row.e, messageDate: msgDate)
            guard ns != row.s, let st = try? db.prepare(
                "UPDATE events SET starts_at=?, ends_at=? WHERE id=?;") else { continue }
            st.bindAll([ns.map { SQLiteValue.text($0) } ?? .null,
                        ne.map { SQLiteValue.text($0) } ?? .null,
                        .int(row.id)])
            _ = try? st.step()
            st.finalize()
        }

        if let st = try? db.prepare(
            "INSERT INTO ingest_state(key,value) VALUES('repair_years_v1','1') " +
            "ON CONFLICT(key) DO UPDATE SET value='1';") {
            _ = try? st.step()
            st.finalize()
        }
    }

    // MARK: - Estado de aprobación (UI)

    /// Preferencia: agendar automáticamente los eventos nuevos.
    func autoSchedule() -> Bool {
        var v = false
        try? db.query("SELECT value FROM ingest_state WHERE key='auto_schedule';") { r in
            v = (r.text(0) == "1")
        }
        return v
    }

    func setAutoSchedule(_ on: Bool) throws {
        let st = try db.prepare(
            "INSERT INTO ingest_state(key,value) VALUES('auto_schedule',?) " +
            "ON CONFLICT(key) DO UPDATE SET value=excluded.value;")
        defer { st.finalize() }
        st.bindAll([.text(on ? "1" : "0")])
        try st.step()
    }

    func setApproved(eventID: Int64, _ approved: Bool) throws {
        let st = try db.prepare("UPDATE events SET approved=? WHERE id=?;")
        defer { st.finalize() }
        st.bindAll([.int(approved ? 1 : 0), .int(eventID)])
        try st.step()
    }

    func dismissEvent(eventID: Int64) throws {
        let st = try db.prepare("UPDATE events SET dismissed=1 WHERE id=?;")
        defer { st.finalize() }
        st.bindAll([.int(eventID)])
        try st.step()
    }

    func markAddedToCalendar(eventID: Int64) throws {
        let st = try db.prepare("UPDATE events SET added_to_calendar=1 WHERE id=?;")
        defer { st.finalize() }
        st.bindAll([.int(eventID)])
        try st.step()
    }

    // MARK: - Cursor

    func cursor() throws -> Int64 {
        var value: Int64 = 0
        try db.query("SELECT value FROM ingest_state WHERE key = 'last_pk';") { r in
            value = Int64(r.text(0) ?? "0") ?? 0
        }
        return value
    }

    func setCursor(_ pk: Int64) throws {
        let st = try db.prepare(
            "INSERT INTO ingest_state(key, value) VALUES('last_pk', ?) " +
            "ON CONFLICT(key) DO UPDATE SET value = excluded.value;")
        defer { st.finalize() }
        st.bindAll([.text(String(pk))])
        try st.step()
    }

    /// Cursor POR CHAT (último Z_PK procesado de ese chat). Un chat nuevo arranca en 0,
    /// así hace backfill de su ventana reciente al agregarlo a la whitelist.
    func chatCursor(_ chatPK: Int64) throws -> Int64 {
        var v: Int64 = 0
        try db.query("SELECT value FROM ingest_state WHERE key = ?;",
                     bind: [.text("cursor:\(chatPK)")]) { v = Int64($0.text(0) ?? "0") ?? 0 }
        return v
    }

    func setChatCursor(_ chatPK: Int64, _ value: Int64) throws {
        let st = try db.prepare(
            "INSERT INTO ingest_state(key, value) VALUES(?, ?) " +
            "ON CONFLICT(key) DO UPDATE SET value = excluded.value;")
        defer { st.finalize() }
        st.bindAll([.text("cursor:\(chatPK)"), .text(String(value))])
        try st.step()
    }

    // MARK: - Insertar mensaje importante

    private let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()

    /// Inserta (idempotente por stanza_id). Devuelve el id de la fila, o nil si ya existía.
    @discardableResult
    func upsertMessage(_ m: SourceMessage, ocrText: String?) throws -> Int64? {
        let st = try db.prepare("""
        INSERT INTO messages(stanza_id, source_pk, date, chat, is_group, sender,
                             is_mine, type, text, media_path, ocr_text)
        VALUES(?,?,?,?,?,?,?,?,?,?,?)
        ON CONFLICT(stanza_id) DO NOTHING;
        """)
        defer { st.finalize() }
        st.bindAll([
            .text(m.stanzaID),
            .int(m.pk),
            .text(iso.string(from: m.date)),
            .text(m.chatName),
            .int(m.isGroup ? 1 : 0),
            m.pushName.map { SQLiteValue.text($0) } ?? .null,
            .int(m.isFromMe ? 1 : 0),
            .int(m.type),
            m.text.map { SQLiteValue.text($0) } ?? .null,
            m.mediaLocalPath.map { SQLiteValue.text($0) } ?? .null,
            ocrText.map { SQLiteValue.text($0) } ?? .null,
        ])
        try st.step()
        // Nota: con DO NOTHING no distinguimos insert de no-op sin un SELECT extra.
        // Para esta fase alcanza con la garantía de unicidad.
        return nil
    }

    // MARK: - Extracción de eventos (etapa 2)

    struct PendingMessage { let id: Int64; let text: String; let date: Date }

    /// Mensajes importantes que todavía no pasaron por el extractor, con texto utilizable.
    /// Orden por FECHA del mensaje (desc): lo más reciente primero, que es lo más
    /// probable que contenga eventos próximos. Antes era por id (orden de inserción),
    /// lo que podía sepultar un evento reciente detrás de backfill de otros chats.
    func pendingForExtraction(limit: Int) throws -> [PendingMessage] {
        var out: [PendingMessage] = []
        let sql = """
        SELECT id, date, COALESCE(NULLIF(text,''), ocr_text) AS body
        FROM messages
        WHERE extracted = 0 AND body IS NOT NULL AND body <> ''
        ORDER BY date DESC
        LIMIT ?;
        """
        try db.query(sql, bind: [.int(Int64(limit))]) { r in
            guard let body = r.text(2) else { return }
            let date = ISO8601DateFormatter().date(from: r.text(1) ?? "") ?? Date()
            out.append(PendingMessage(id: r.int(0), text: body, date: date))
        }
        return out
    }

    /// Cantidad de candidatos que todavía esperan al extractor (para progreso de UI).
    func pendingCount() throws -> Int {
        var n = 0
        try db.query("""
        SELECT COUNT(*) FROM messages
        WHERE extracted = 0 AND COALESCE(NULLIF(text,''), ocr_text) IS NOT NULL
          AND COALESCE(NULLIF(text,''), ocr_text) <> '';
        """) { n = Int($0.int(0)) }
        return n
    }

    func markExtracted(_ id: Int64) throws {
        let st = try db.prepare("UPDATE messages SET extracted = 1 WHERE id = ?;")
        defer { st.finalize() }
        st.bindAll([.int(id)])
        try st.step()
    }

    // MARK: - Consultas (para el servidor MCP) — siempre sobre la base propia

    /// Busca en el texto guardado (texto del mensaje u OCR). Case-insensitive.
    func searchMessages(query: String, limit: Int) throws -> [[String: Any]] {
        let like = "%\(query)%"
        return try db.rows("""
        SELECT date, chat, is_group, sender, is_mine,
               COALESCE(NULLIF(text,''), ocr_text) AS texto
        FROM messages
        WHERE text LIKE ? COLLATE NOCASE OR ocr_text LIKE ? COLLATE NOCASE
        ORDER BY date DESC
        LIMIT ?;
        """, bind: [.text(like), .text(like), .int(Int64(limit))])
    }

    /// Lista eventos extraídos, opcionalmente desde una fecha ISO (por starts_at).
    func listEvents(since: String?, limit: Int) throws -> [[String: Any]] {
        var sql = """
        SELECT e.id, m.chat, m.is_group, m.date AS fecha_mensaje, m.sender, m.source_pk, m.stanza_id,
               e.title, e.starts_at, e.ends_at, e.location, e.confidence, e.source,
               e.approved, e.added_to_calendar, m.media_path,
               m.text AS texto_msg, m.ocr_text AS ocr,
               COALESCE(NULLIF(m.text,''), m.ocr_text) AS texto
        FROM events e
        JOIN messages m ON e.message_id = m.id
        WHERE e.dismissed = 0
        """
        var binds: [SQLiteValue] = []
        if let since {
            sql += "\nAND e.starts_at >= ?"
            binds.append(.text(since))
        }
        sql += "\nORDER BY e.starts_at ASC\nLIMIT ?;"
        binds.append(.int(Int64(limit)))
        return try db.rows(sql, bind: binds)
    }

    /// Resumen de estado de la base propia.
    func stats() throws -> [String: Any] {
        var r: [String: Any] = [:]
        try db.query("SELECT (SELECT COUNT(*) FROM messages), (SELECT COUNT(*) FROM events), (SELECT COUNT(*) FROM messages WHERE extracted=0);") { st in
            r["mensajes"] = st.int(0)
            r["eventos"] = st.int(1)
            r["pendientes_extraccion"] = st.int(2)
        }
        r["cursor"] = (try? cursor()) ?? 0
        return r
    }

    func insertEvent(messageID: Int64, _ e: ExtractedEvent) throws {
        let st = try db.prepare("""
        INSERT INTO events(message_id, title, starts_at, ends_at, location, confidence, source)
        VALUES(?,?,?,?,?,?,?);
        """)
        defer { st.finalize() }
        st.bindAll([
            .int(messageID),
            e.title.map { SQLiteValue.text($0) } ?? .null,
            e.startsAt.map { SQLiteValue.text($0) } ?? .null,
            e.endsAt.map { SQLiteValue.text($0) } ?? .null,
            e.location.map { SQLiteValue.text($0) } ?? .null,
            .double(e.confidence),
            .text(e.source),
        ])
        try st.step()
    }
}
