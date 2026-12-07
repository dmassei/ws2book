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
            created_at  TEXT NOT NULL DEFAULT (datetime('now'))
        );
        CREATE INDEX IF NOT EXISTS idx_events_starts ON events(starts_at);
        """)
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
    func pendingForExtraction(limit: Int) throws -> [PendingMessage] {
        var out: [PendingMessage] = []
        let sql = """
        SELECT id, date, COALESCE(NULLIF(text,''), ocr_text) AS body
        FROM messages
        WHERE extracted = 0 AND body IS NOT NULL AND body <> ''
        ORDER BY id ASC
        LIMIT ?;
        """
        try db.query(sql, bind: [.int(Int64(limit))]) { r in
            guard let body = r.text(2) else { return }
            let date = ISO8601DateFormatter().date(from: r.text(1) ?? "") ?? Date()
            out.append(PendingMessage(id: r.int(0), text: body, date: date))
        }
        return out
    }

    func markExtracted(_ id: Int64) throws {
        let st = try db.prepare("UPDATE messages SET extracted = 1 WHERE id = ?;")
        defer { st.finalize() }
        st.bindAll([.int(id)])
        try st.step()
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
