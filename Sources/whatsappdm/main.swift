import Foundation

let version = "0.1.0"

func usage() {
    print("""
    whatsappdm \(version) — lector solo-lectura de WhatsApp Desktop

    Uso:
      whatsappdm chats [--min N]   Lista chats (nombre, tipo, #mensajes) para la lista blanca
      whatsappdm scan              Procesa un lote incremental y termina
      whatsappdm extract [--limit N]  Corre el extractor LLM sobre candidatos pendientes
      whatsappdm run               Modo servicio (sondeo continuo)
      whatsappdm mcp               Servidor MCP (JSON-RPC por stdio) sobre la base propia
      whatsappdm ui                Abre la interfaz gráfica (whitelist, eventos, calendario)
      whatsappdm version           Versión

    Variables de entorno:
      WHATSAPPDM_SOURCE     Ruta al ChatStorage de origen (default: Group Container real)
      WHATSAPPDM_DATA       Ruta de la base propia (default: Application Support/WhatsappDM)
      WHATSAPPDM_WHITELIST  Ruta del whitelist.json
      WHATSAPPDM_PROVIDER   ollama (default, local y gratis) | anthropic
      WHATSAPPDM_MODEL      Modelo. ollama: default qwen2.5:7b. anthropic: default claude-opus-5-5
      WHATSAPPDM_OLLAMA_URL URL de Ollama (default http://localhost:11434)
      ANTHROPIC_API_KEY     Clave de la API de Claude (solo si WHATSAPPDM_PROVIDER=anthropic)
      WHATSAPPDM_MIN_CONFIDENCE  Umbral de confianza para quedarse el evento (default 0.6)
    """)
}

let args = Array(CommandLine.arguments.dropFirst())
// Si se abre como .app (doble clic), sin argumentos, arrancar la UI.
let inAppBundle = Bundle.main.bundlePath.hasSuffix(".app")
    || Bundle.main.bundlePath.contains(".app/Contents/")
let cmd = args.first ?? (inAppBundle ? "ui" : "help")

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
