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

    /// Mensajes de contexto alrededor de un mensaje (por su Z_PK), misma sesión.
    /// Z_PK es global y no contiguo, así que se ordena por posición dentro de la sesión.
    func contextMessages(aroundPK pk: Int64, before: Int = 8, after: Int = 2) throws -> [ContextMessage] {
        var sess: Int64?
        try db.query("SELECT ZCHATSESSION FROM ZWAMESSAGE WHERE Z_PK = ?;", bind: [.int(pk)]) { sess = $0.int(0) }
        guard let sess else { return [] }

        let cols = "Z_PK, ZMESSAGEDATE, ZISFROMME, ZPUSHNAME, ZTEXT, ZMESSAGETYPE"
        func make(_ r: Statement) -> ContextMessage {
            let f = DateFormatter(); f.locale = Locale(identifier: "es_AR"); f.dateFormat = "d MMM HH:mm"
            let body: String
            if let t = r.text(4), !t.isEmpty { body = t }
            else {
                switch r.int(5) {
                case 1: body = "🖼️ [imagen]"
                case 2: body = "🎞️ [video]"
                case 3: body = "🎤 [audio]"
                case 8: body = "📎 [documento]"
                case 15: body = "[sticker]"
                default: body = "[sin texto]"
                }
            }
            let isMe = r.int(2) == 1
            return ContextMessage(
                id: r.int(0),
                timeDisplay: f.string(from: date(fromCoreData: r.double(1))),
                isFromMe: isMe,
                sender: isMe ? "Yo" : (r.text(3) ?? ""),
                text: body,
                isAnchor: r.int(0) == pk)
        }

        var pre: [ContextMessage] = []
        try db.query("SELECT \(cols) FROM ZWAMESSAGE WHERE ZCHATSESSION=? AND Z_PK<? ORDER BY Z_PK DESC LIMIT ?;",
                     bind: [.int(sess), .int(pk), .int(Int64(before))]) { pre.append(make($0)) }
        var out = Array(pre.reversed())
        try db.query("SELECT \(cols) FROM ZWAMESSAGE WHERE ZCHATSESSION=? AND Z_PK>=? ORDER BY Z_PK ASC LIMIT ?;",
                     bind: [.int(sess), .int(pk), .int(Int64(after + 1))]) { out.append(make($0)) }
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
        let sql = """
        SELECT m.Z_PK, m.ZSTANZAID, m.ZMESSAGEDATE, m.ZISFROMME, m.ZMESSAGETYPE,
               m.ZTEXT, m.ZPUSHNAME, cs.Z_PK, cs.ZPARTNERNAME, cs.ZSESSIONTYPE,
               mi.ZMEDIALOCALPATH
        FROM ZWAMESSAGE m
        JOIN ZWACHATSESSION cs ON m.ZCHATSESSION = cs.Z_PK
        LEFT JOIN ZWAMEDIAITEM mi ON m.ZMEDIAITEM = mi.Z_PK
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
