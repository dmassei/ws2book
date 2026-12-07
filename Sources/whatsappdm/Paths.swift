import Foundation

/// Rutas y constantes del proyecto.
enum Paths {
    /// Offset Core Data (segundos desde 2001-01-01 UTC) -> Unix epoch.
    static let coreDataEpochOffset: Double = 978_307_200

    /// Base de origen de WhatsApp Desktop (solo lectura).
    /// Durante el desarrollo se puede apuntar a la copia local con WHATSAPPDM_SOURCE.
    static var sourceDB: URL {
        if let override = ProcessInfo.processInfo.environment["WHATSAPPDM_SOURCE"] {
            return URL(fileURLWithPath: override)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home
            .appendingPathComponent("Library/Group Containers")
            .appendingPathComponent("group.net.whatsapp.WhatsApp.shared")
            .appendingPathComponent("ChatStorage.sqlite")
    }

    /// Carpeta donde WhatsApp guarda los adjuntos locales (base para ZMEDIALOCALPATH).
    static var mediaRoot: URL {
        sourceDB.deletingLastPathComponent().appendingPathComponent("Message/Media")
    }

    /// Base propia (fuera de la carpeta de WhatsApp).
    static var ownDB: URL {
        if let override = ProcessInfo.processInfo.environment["WHATSAPPDM_DATA"] {
            return URL(fileURLWithPath: override)
        }
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WhatsappDM", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support.appendingPathComponent("whatsappdm.sqlite")
    }

    /// Config de lista blanca. Busca ./whitelist.json y luego ~/.config/whatsappdm/whitelist.json.
    static var whitelist: URL? {
        if let override = ProcessInfo.processInfo.environment["WHATSAPPDM_WHITELIST"] {
            return URL(fileURLWithPath: override)
        }
        let fm = FileManager.default
        let local = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("whitelist.json")
        if fm.fileExists(atPath: local.path) { return local }
        let home = fm.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/whatsappdm/whitelist.json")
        if fm.fileExists(atPath: home.path) { return home }
        return nil
    }
}
