import Foundation

/// Lectura SOLO LECTURA del ChatStorage de WhatsApp.
/// Nunca escribe, nunca hace checkpoint del -wal.
final class SourceDB {
    private let db: SQLiteDB

    init(path: URL = Paths.sourceDB) throws {
        self.db = try SQLiteDB(path: path.path, readOnly: true)
        // Reforzar solo lectura a nivel de conexión.
        try? db.exec("PRAGMA query_only = ON;")
    }

    /// ¿Se puede leer realmente la base de WhatsApp? Sin Full Disk Access el open
    /// puede pasar pero la primera lectura falla (TCC), así que probamos una lectura
    /// mínima. Sirve para avisarle al usuario en la UI en vez de mostrar todo vacío.
    static func isAccessible() -> Bool {
        guard let src = try? SourceDB() else { return false }
        var ok = false
        try? src.db.query("SELECT name FROM sqlite_master LIMIT 1;") { _ in ok = true }
        return ok
    }

    private func date(fromCoreData v: Double) -> Date {
        Date(timeIntervalSince1970: v + Paths.coreDataEpochOffset)
    }

    /// Lista chats con conteo de mensajes y última fecha. Para elegir la lista blanca.
    func listChats(minMessages: Int64 = 1) throws -> [Chat] {
        var out: [Chat] = []
        let sql = """
        SELECT cs.Z_PK, cs.ZPARTNERNAME, cs.ZCONTACTJID, cs.ZSESSIONTYPE,
               cs.ZLASTMESSAGEDATE, COUNT(m.Z_PK) AS cnt
        FROM ZWACHATSESSION cs
        LEFT JOIN ZWAMESSAGE m ON m.ZCHATSESSION = cs.Z_PK
        GROUP BY cs.Z_PK
        HAVING cnt >= ?
        ORDER BY cs.ZLASTMESSAGEDATE DESC;
        """
        try db.query(sql, bind: [.int(minMessages)]) { r in
            let lastRaw = r.double(4)
            out.append(Chat(
                pk: r.int(0),
                partnerName: r.text(1) ?? "(sin nombre)",
                contactJID: r.text(2) ?? "",
                isGroup: r.int(3) == 1,
                messageCount: r.int(5),
                lastMessageDate: lastRaw > 0 ? date(fromCoreData: lastRaw) : nil
            ))
        }
        return out
    }

    struct ImageMsg { let pk: Int64; let chat: String; let date: Date; let mediaPath: String? }

    /// Imágenes recientes de los chats dados (para el diagnóstico de OCR).
    func imageMessages(chatPKs: [Int64], sinceDays: Int, limit: Int) throws -> [ImageMsg] {
        let cutoff = Date().addingTimeInterval(-Double(sinceDays) * 86_400)
            .timeIntervalSince1970 - Paths.coreDataEpochOffset
        let filter = chatPKs.isEmpty ? ""
            : "AND m.ZCHATSESSION IN (\(chatPKs.map(String.init).joined(separator: ",")))"
        var out: [ImageMsg] = []
        try db.query("""
        SELECT m.Z_PK, cs.ZPARTNERNAME, m.ZMESSAGEDATE, mi.ZMEDIALOCALPATH
        FROM ZWAMESSAGE m
        JOIN ZWACHATSESSION cs ON m.ZCHATSESSION = cs.Z_PK
        LEFT JOIN ZWAMEDIAITEM mi ON m.ZMEDIAITEM = mi.Z_PK
        WHERE m.ZMESSAGETYPE = 1 AND m.ZMESSAGEDATE > ? \(filter)
        ORDER BY m.ZMESSAGEDATE DESC LIMIT ?;
        """, bind: [.double(cutoff), .int(Int64(limit))]) { r in
            out.append(ImageMsg(pk: r.int(0), chat: r.text(1) ?? "",
                                date: self.date(fromCoreData: r.double(2)), mediaPath: r.text(3)))
        }
        return out
    }

    /// Fila cruda de contexto (con fecha para detectar ráfagas).
    private struct RawCtx {
        let pk: Int64; let date: Double; let isMe: Bool
        let sender: String?; let text: String?; let type: Int64
    }

    /// SELECT con el nombre del remitente resuelto. En grupos, ZPUSHNAME del mensaje
    /// trae un código, no un nombre; el nombre legible sale del contacto agendado
    /// (ZWAGROUPMEMBER.ZCONTACTNAME) o del push name del perfil (ZWAPROFILEPUSHNAME,
    /// unido por el JID del miembro). En chats 1:1 cae al nombre del partner.
    private static let ctxSelect = """
    SELECT m.Z_PK, m.ZMESSAGEDATE, m.ZISFROMME,
           COALESCE(NULLIF(gm.ZCONTACTNAME,''), NULLIF(pp.ZPUSHNAME,''),
                    NULLIF(gm.ZFIRSTNAME,''),
                    CASE WHEN cs.ZSESSIONTYPE=0 THEN cs.ZPARTNERNAME ELSE '' END) AS sender,
           m.ZTEXT, m.ZMESSAGETYPE
    FROM ZWAMESSAGE m
    JOIN ZWACHATSESSION cs ON m.ZCHATSESSION = cs.Z_PK
    LEFT JOIN ZWAGROUPMEMBER gm ON m.ZGROUPMEMBER = gm.Z_PK
    LEFT JOIN ZWAPROFILEPUSHNAME pp ON pp.ZJID = gm.ZMEMBERJID
    """

    /// Mensajes de contexto alrededor de un mensaje (por su Z_PK), misma sesión.
    /// En vez de un N fijo, elige la VENTANA por ráfaga de conversación: camina hacia
    /// atrás (y hacia adelante) hasta un salto de tiempo grande entre mensajes
    /// consecutivos (= probable cambio de tema), con un piso mínimo para dar contexto
    /// y un techo para no traer medio chat. El salto se regula con WS2BOOK_CONTEXT_GAP_MIN
    /// (minutos, por defecto 180). Z_PK es global y no contiguo, así que se ordena por
    /// posición dentro de la sesión.
    func contextMessages(aroundPK pk: Int64, maxBefore: Int = 40, maxAfter: Int = 12) throws -> [ContextMessage] {
        var sess: Int64?; var anchorDate = 0.0
        try db.query("SELECT ZCHATSESSION, ZMESSAGEDATE FROM ZWAMESSAGE WHERE Z_PK = ?;", bind: [.int(pk)]) {
            sess = $0.int(0); anchorDate = $0.double(1)
        }
        guard let sess else { return [] }

        let gapSeconds = (Double(ProcessInfo.processInfo.environment["WS2BOOK_CONTEXT_GAP_MIN"] ?? "") ?? 180) * 60
        let minBefore = 3, minAfter = 1

        func collect(_ sql: String, _ binds: [SQLiteValue]) throws -> [RawCtx] {
            var out: [RawCtx] = []
            try db.query(sql, bind: binds) { r in
                out.append(RawCtx(pk: r.int(0), date: r.double(1), isMe: r.int(2) == 1,
                                  sender: r.text(3), text: r.text(4), type: r.int(5)))
            }
            return out
        }

        // Pool hacia atrás (del más cercano al anchor al más lejano) y hacia adelante.
        let prePool = try collect(
            "\(SourceDB.ctxSelect) WHERE m.ZCHATSESSION=? AND m.Z_PK<? ORDER BY m.Z_PK DESC LIMIT ?;",
            [.int(sess), .int(pk), .int(Int64(maxBefore))])
        let postPool = try collect(
            "\(SourceDB.ctxSelect) WHERE m.ZCHATSESSION=? AND m.Z_PK>? ORDER BY m.Z_PK ASC LIMIT ?;",
            [.int(sess), .int(pk), .int(Int64(maxAfter))])

        // Caminar hacia atrás: cortar en el primer salto grande pasado el piso.
        var keptPre: [RawCtx] = []
        var prev = anchorDate
        for (idx, m) in prePool.enumerated() {
            if idx >= minBefore && (prev - m.date) > gapSeconds { break }
            keptPre.append(m); prev = m.date
        }
        // Caminar hacia adelante igual.
        var keptPost: [RawCtx] = []
        prev = anchorDate
        for (idx, m) in postPool.enumerated() {
            if idx >= minAfter && (m.date - prev) > gapSeconds { break }
            keptPost.append(m); prev = m.date
        }

        func make(_ m: RawCtx) -> ContextMessage {
            let f = DateFormatter(); f.locale = Loc.displayLocale; f.dateFormat = "d MMM HH:mm"
            let body: String
            if let t = m.text, !t.isEmpty { body = t }
            else {
                switch m.type {
                case 1: body = Loc.t("🖼️ [image]", "🖼️ [imagen]")
                case 2: body = Loc.t("🎞️ [video]", "🎞️ [video]")
                case 3: body = Loc.t("🎤 [audio]", "🎤 [audio]")
                case 8: body = Loc.t("📎 [document]", "📎 [documento]")
                case 15: body = Loc.t("[sticker]", "[sticker]")
                default: body = Loc.t("[no text]", "[sin texto]")
                }
            }
            return ContextMessage(
                id: m.pk,
                timeDisplay: f.string(from: date(fromCoreData: m.date)),
                isFromMe: m.isMe,
                sender: m.isMe ? Loc.t("Me", "Yo") : (m.sender ?? ""),
                text: body,
                isAnchor: m.pk == pk)
        }

        // Orden cronológico: pre (lejano→cercano) + anchor + post.
        var out = keptPre.reversed().map(make)
        try db.query("\(SourceDB.ctxSelect) WHERE m.Z_PK=?;", bind: [.int(pk)]) {
            out.append(make(RawCtx(pk: $0.int(0), date: $0.double(1), isMe: $0.int(2) == 1,
                                   sender: $0.text(3), text: $0.text(4), type: $0.int(5))))
        }
        out.append(contentsOf: keptPost.map(make))
        return out
    }

    /// Trae mensajes nuevos (Z_PK > cursor) de los chats dados, ordenados por Z_PK.
    /// Si `chatPKs` es vacío, trae de todos los chats. `sinceDays` acota a mensajes
    /// recientes (para la agenda: lo viejo son eventos pasados).
    func fetchNewMessages(afterPK cursor: Int64, chatPKs: [Int64], limit: Int = 500,
                          sinceDays: Int? = nil) throws -> [SourceMessage] {
        var out: [SourceMessage] = []
        let filter = chatPKs.isEmpty
            ? ""
            : "AND m.ZCHATSESSION IN (\(chatPKs.map(String.init).joined(separator: ",")))"
        var dateFilter = ""
        var binds: [SQLiteValue] = [.int(cursor)]
        if let sinceDays {
            let cutoff = Date().addingTimeInterval(-Double(sinceDays) * 86_400)
                .timeIntervalSince1970 - Paths.coreDataEpochOffset
            dateFilter = "AND m.ZMESSAGEDATE > ?"
            binds.append(.double(cutoff))
        }
        binds.append(.int(Int64(limit)))
        // El remitente se resuelve como en el contexto: en grupos ZPUSHNAME del mensaje
        // es un código, el nombre legible sale del contacto o del push name del perfil.
        let sql = """
        SELECT m.Z_PK, m.ZSTANZAID, m.ZMESSAGEDATE, m.ZISFROMME, m.ZMESSAGETYPE,
               m.ZTEXT,
               COALESCE(NULLIF(gm.ZCONTACTNAME,''), NULLIF(pp.ZPUSHNAME,''),
                        NULLIF(gm.ZFIRSTNAME,''),
                        CASE WHEN cs.ZSESSIONTYPE=0 THEN cs.ZPARTNERNAME ELSE '' END) AS sender,
               cs.Z_PK, cs.ZPARTNERNAME, cs.ZSESSIONTYPE,
               mi.ZMEDIALOCALPATH
        FROM ZWAMESSAGE m
        JOIN ZWACHATSESSION cs ON m.ZCHATSESSION = cs.Z_PK
        LEFT JOIN ZWAMEDIAITEM mi ON m.ZMEDIAITEM = mi.Z_PK
        LEFT JOIN ZWAGROUPMEMBER gm ON m.ZGROUPMEMBER = gm.Z_PK
        LEFT JOIN ZWAPROFILEPUSHNAME pp ON pp.ZJID = gm.ZMEMBERJID
        WHERE m.Z_PK > ? \(filter) \(dateFilter)
        ORDER BY m.Z_PK ASC
        LIMIT ?;
        """
        try db.query(sql, bind: binds) { r in
            guard let stanza = r.text(1), !stanza.isEmpty else { return }
            out.append(SourceMessage(
                pk: r.int(0),
                stanzaID: stanza,
                date: date(fromCoreData: r.double(2)),
                isFromMe: r.int(3) == 1,
                type: r.int(4),
                text: r.text(5),
                pushName: r.text(6),
                chatPK: r.int(7),
                chatName: r.text(8) ?? "(sin nombre)",
                isGroup: r.int(9) == 1,
                mediaLocalPath: r.text(10)
            ))
        }
        return out
    }
}
