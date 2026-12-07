import Foundation

let version = "0.1.0"

func usage() {
    print("""
    whatsappdm \(version) — lector solo-lectura de WhatsApp Desktop

    Uso:
      whatsappdm chats [--min N]   Lista chats (nombre, tipo, #mensajes) para la lista blanca
      whatsappdm scan              Procesa un lote incremental y termina
      whatsappdm run               Modo servicio (sondeo continuo)
      whatsappdm version           Versión

    Variables de entorno:
      WHATSAPPDM_SOURCE     Ruta al ChatStorage de origen (default: Group Container real)
      WHATSAPPDM_DATA       Ruta de la base propia (default: Application Support/WhatsappDM)
      WHATSAPPDM_WHITELIST  Ruta del whitelist.json
    """)
}

let args = Array(CommandLine.arguments.dropFirst())
let cmd = args.first ?? "help"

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

    case "run":
        try Service().runLoop()

    case "version", "--version", "-v":
        print(version)

    default:
        usage()
    }
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
