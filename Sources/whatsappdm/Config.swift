import Foundation

/// Lista blanca de chats a procesar. Config en JSON (editable a mano).
struct Whitelist: Codable {
    /// Z_PK de los chats a incluir. Si está vacío y `includeAll` es false, no se procesa nada.
    var chatPKs: [Int64] = []
    /// Nombres de chat a incluir (match exacto por ZPARTNERNAME), alternativa a los PK.
    var chatNames: [String] = []
    /// JIDs de contacto/grupo a incluir.
    var contactJIDs: [String] = []
    /// Si es true, procesa todos los chats (ignora los filtros de arriba).
    var includeAll: Bool = false

    static func load(from url: URL? = Paths.whitelist) -> Whitelist {
        guard let url, let data = try? Data(contentsOf: url) else {
            return Whitelist()  // sin config => lista vacía => no procesa nada
        }
        return (try? JSONDecoder().decode(Whitelist.self, from: data)) ?? Whitelist()
    }

    /// Dónde guardar: el whitelist.json existente, o uno por defecto en ~/.config.
    static var saveURL: URL {
        if let existing = Paths.whitelist { return existing }
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/whatsappdm", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("whitelist.json")
    }

    func save(to url: URL = Whitelist.saveURL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(self).write(to: url)
    }

    /// Resuelve los Z_PK finales a partir de los chats del origen.
    func resolvePKs(allChats: [Chat]) -> [Int64] {
        if includeAll { return [] } // vacío = sin filtro en SourceDB.fetchNewMessages
        var set = Set(chatPKs)
        for c in allChats {
            if chatNames.contains(c.partnerName) { set.insert(c.pk) }
            if contactJIDs.contains(c.contactJID) { set.insert(c.pk) }
        }
        return Array(set)
    }
}
