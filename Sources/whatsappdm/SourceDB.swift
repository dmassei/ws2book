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

    /// Trae mensajes nuevos (Z_PK > cursor) de los chats dados, ordenados por Z_PK.
    /// Si `chatPKs` es vacío, trae de todos los chats.
    func fetchNewMessages(afterPK cursor: Int64, chatPKs: [Int64], limit: Int = 500) throws -> [SourceMessage] {
        var out: [SourceMessage] = []
        let filter = chatPKs.isEmpty
            ? ""
            : "AND m.ZCHATSESSION IN (\(chatPKs.map(String.init).joined(separator: ",")))"
        let sql = """
        SELECT m.Z_PK, m.ZSTANZAID, m.ZMESSAGEDATE, m.ZISFROMME, m.ZMESSAGETYPE,
               m.ZTEXT, m.ZPUSHNAME, cs.Z_PK, cs.ZPARTNERNAME, cs.ZSESSIONTYPE,
               mi.ZMEDIALOCALPATH
        FROM ZWAMESSAGE m
        JOIN ZWACHATSESSION cs ON m.ZCHATSESSION = cs.Z_PK
        LEFT JOIN ZWAMEDIAITEM mi ON m.ZMEDIAITEM = mi.Z_PK
        WHERE m.Z_PK > ? \(filter)
        ORDER BY m.Z_PK ASC
        LIMIT ?;
        """
        try db.query(sql, bind: [.int(cursor), .int(Int64(limit))]) { r in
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
