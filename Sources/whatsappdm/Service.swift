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

    /// Etapa 2: corre el extractor LLM sobre los candidatos pendientes.
    /// Devuelve (procesados, eventos encontrados). Proveedor por WHATSAPPDM_PROVIDER
    /// (ollama por defecto, local y gratis; anthropic requiere ANTHROPIC_API_KEY).
    @discardableResult
    func extractPending(limit: Int = 100) throws -> (processed: Int, events: Int) {
        let client = try LLMProvider.make()
        let minConf = Double(ProcessInfo.processInfo.environment["WHATSAPPDM_MIN_CONFIDENCE"] ?? "") ?? 0.6
        let extractor = LLMEventExtractor(client: client, minConfidence: minConf)

        let pending = try store.pendingForExtraction(limit: limit)
        var processed = 0, events = 0
        for m in pending {
            // "now" = la fecha del mensaje, para resolver fechas relativas.
            if let ev = extractor.extract(text: m.text, now: m.date) {
                try store.insertEvent(messageID: m.id, ev)
                events += 1
            }
            try store.markExtracted(m.id)
            processed += 1
        }
        return (processed, events)
    }

    /// Modo servicio: reacciona a cambios del -wal vía FSEvents, con sondeo de respaldo.
    /// Todas las corridas se serializan en una cola propia (scanOnce no es reentrante).
    func runLoop(interval: TimeInterval = 45) -> Never {
        let dir = Paths.sourceDB.deletingLastPathComponent().path
        log("servicio iniciado (watch \(dir), sondeo \(Int(interval))s)")

        let scanQueue = DispatchQueue(label: "whatsappdm.scan")
        let runScan: @Sendable () -> Void = { [self] in
            scanQueue.async {
                do {
                    let r = try self.scanOnce()
                    if r.read > 0 { self.log("scan: leídos \(r.read), guardados \(r.saved)") }
                } catch {
                    self.log("error en scan: \(error)")  // sin texto de mensajes en logs
                }
            }
        }

        runScan()  // corrida inicial (backfill de lo pendiente)

        let watcher = FileWatcher(paths: [dir]) { runScan() }
        watcher.start()

        // Sondeo de respaldo por si FSEvents pierde algún cambio.
        let timer = DispatchSource.makeTimerSource(queue: scanQueue)
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { runScan() }
        timer.resume()

        RunLoop.main.run()   // mantiene vivo el proceso
        fatalError("run loop terminó")  // inalcanzable
    }

    private func log(_ s: String) {
        FileHandle.standardError.write(Data("[whatsappdm] \(s)\n".utf8))
    }
}

extension Service: @unchecked Sendable {}
