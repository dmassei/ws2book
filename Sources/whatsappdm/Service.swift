import Foundation

/// Orquesta el ciclo: leer nuevos -> OCR imágenes -> filtrar importantes -> guardar.
final class Service {
    private let source: SourceDB
    private let store: Store
    private let whitelist: Whitelist

    init() throws {
        self.source = try SourceDB()
        self.store = try Store()
        self.whitelist = Whitelist.load()
    }

    /// Procesa un lote incremental. Devuelve (leídos, guardados).
    @discardableResult
    func scanOnce() throws -> (read: Int, saved: Int) {
        let allChats = try source.listChats()
        let pks = whitelist.resolvePKs(allChats: allChats)

        // Sin lista blanca y sin includeAll => no procesar nada (evita ruido/privacidad).
        if pks.isEmpty && !whitelist.includeAll {
            return (0, 0)
        }

        var cursor = try store.cursor()
        var read = 0, saved = 0

        while true {
            let batch = try source.fetchNewMessages(afterPK: cursor, chatPKs: pks)
            if batch.isEmpty { break }
            for m in batch {
                read += 1
                cursor = max(cursor, m.pk)

                // OCR on-demand solo para imágenes.
                var ocrText: String? = nil
                if m.type == MessageType.image.rawValue, let p = m.mediaLocalPath {
                    ocrText = OCR.text(fromImageAt: p)
                }

                if Heuristics.isImportant(m, ocrText: ocrText) {
                    try store.upsertMessage(m, ocrText: ocrText)
                    saved += 1
                }
            }
            try store.setCursor(cursor)
            if batch.count < 500 { break }  // último lote
        }
        return (read, saved)
    }

    /// Modo servicio: sondeo de respaldo cada `interval` segundos.
    /// (FSEvents sobre el -wal se agrega en la próxima etapa.)
    func runLoop(interval: TimeInterval = 45) throws {
        log("servicio iniciado (intervalo \(Int(interval))s)")
        while true {
            do {
                let r = try scanOnce()
                if r.read > 0 { log("scan: leídos \(r.read), guardados \(r.saved)") }
            } catch {
                log("error en scan: \(error)")  // sin texto de mensajes en logs
            }
            Thread.sleep(forTimeInterval: interval)
        }
    }

    private func log(_ s: String) {
        FileHandle.standardError.write(Data("[whatsappdm] \(s)\n".utf8))
    }
}
