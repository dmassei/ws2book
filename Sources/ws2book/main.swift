import Foundation

let version = "0.1.0"

func usage() {
    print("""
    ws2book \(version) — lector solo-lectura de WhatsApp Desktop

    Uso:
      ws2book chats [--min N]   Lista chats (nombre, tipo, #mensajes) para la lista blanca
      ws2book scan              Procesa un lote incremental y termina
      ws2book extract [--limit N]  Corre el extractor LLM sobre candidatos pendientes
      ws2book run               Modo servicio (sondeo continuo)
      ws2book mcp               Servidor MCP (JSON-RPC por stdio) sobre la base propia
      ws2book doctor           Diagnóstico: verifica OCR de imágenes de la whitelist
      ws2book ui                Abre la interfaz gráfica (whitelist, eventos, calendario)
      ws2book version           Versión

    Variables de entorno:
      WS2BOOK_SOURCE     Ruta al ChatStorage de origen (default: Group Container real)
      WS2BOOK_DATA       Ruta de la base propia (default: Application Support/ws2book)
      WS2BOOK_WHITELIST  Ruta del whitelist.json
      WS2BOOK_PROVIDER   ollama (default, local y gratis) | anthropic
      WS2BOOK_MODEL      Modelo. ollama: default qwen2.5:7b. anthropic: default claude-opus-5-5
      WS2BOOK_OLLAMA_URL URL de Ollama (default http://localhost:11434)
      ANTHROPIC_API_KEY     Clave de la API de Claude (solo si WS2BOOK_PROVIDER=anthropic)
      WS2BOOK_MIN_CONFIDENCE  Umbral de confianza para quedarse el evento (default 0.6)
    """)
}

let args = Array(CommandLine.arguments.dropFirst())
// Si se abre como .app (doble clic), arrancar la UI. Ignorar flags que inyecta el
// sistema al lanzar (p. ej. -AppleLanguages, -NSDocumentRevisionsDebugMode): no son
// comandos, así que no deben caer en la ayuda y dejar la app sin abrir.
let inAppBundle = Bundle.main.bundlePath.hasSuffix(".app")
    || Bundle.main.bundlePath.contains(".app/Contents/")
let firstCmd = args.first
let cmd: String
if let firstCmd, !firstCmd.hasPrefix("-") {
    cmd = firstCmd
} else {
    cmd = inAppBundle ? "ui" : "help"
}

do {
    switch cmd {
    case "chats":
        var minMsgs: Int64 = 1
        if let i = args.firstIndex(of: "--min"), i + 1 < args.count, let n = Int64(args[i + 1]) {
            minMsgs = n
        }
        let chats = try SourceDB().listChats(minMessages: minMsgs)
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd"
        print("PK\tTIPO\t#MSJ\tÚLTIMO\tNOMBRE")
        for c in chats {
            let last = c.lastMessageDate.map { fmt.string(from: $0) } ?? "—"
            let kind = c.isGroup ? "grupo" : "dm"
            print("\(c.pk)\t\(kind)\t\(c.messageCount)\t\(last)\t\(c.partnerName)")
        }
        FileHandle.standardError.write(Data("total: \(chats.count) chats\n".utf8))

    case "scan":
        let r = try Service().scanOnce()
        print("leídos \(r.read), guardados \(r.saved)")

    case "extract":
        var limit = 100
        if let i = args.firstIndex(of: "--limit"), i + 1 < args.count, let n = Int(args[i + 1]) {
            limit = n
        }
        let r = try Service().extractPending(limit: limit)
        print("procesados \(r.processed), eventos \(r.events)")

    case "run":
        try Service().runLoop()

    case "doctor":
        let chats = try SourceDB().listChats()
        let wl = Whitelist.load()
        let pks = wl.resolvePKs(allChats: chats)
        print("Base de media: \(Paths.mediaRoot.path)")
        print("Chats en whitelist: \(wl.includeAll ? chats.count : pks.count)")
        let imgs = try SourceDB().imageMessages(chatPKs: pks, sinceDays: 90, limit: 40)
        print("Imágenes recientes (90 días): \(imgs.count)")
        var found = 0, ocrOk = 0, shown = 0
        for im in imgs {
            guard let p = im.mediaPath else { continue }
            let url = OCR.resolve(mediaLocalPath: p)
            let exists = url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            if exists { found += 1 }
            var txt: String?
            if exists { txt = OCR.text(fromImageAt: p) }
            if let t = txt, !t.isEmpty { ocrOk += 1 }
            if shown < 5 {
                shown += 1
                let ocrInfo = (txt?.isEmpty == false) ? "OCR sí: \(txt!.prefix(45))…"
                    : (exists ? "OCR vacío" : "ARCHIVO FALTA")
                print("· \(im.chat): \(ocrInfo)")
            }
        }
        print("Resumen: \(imgs.count) imágenes · \(found) con archivo · \(ocrOk) con texto OCR")

    case "mcp":
        try MCPServer().run()

    case "ui":
        launchUI()

    case "version", "--version", "-v":
        print(version)

    default:
        usage()
    }
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
