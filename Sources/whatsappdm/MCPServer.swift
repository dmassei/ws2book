import Foundation

/// Servidor MCP mínimo: JSON-RPC 2.0 sobre stdio, Swift puro (solo Foundation).
/// Sin SDK ni dependencias: mantiene el binario standalone.
/// Expone SOLO lecturas de la base propia; nunca toca el origen de WhatsApp.
final class MCPServer {
    private let store: Store
    private let serverVersion = "0.1.0"
    private let defaultProtocol = "2024-11-05"

    init() throws { self.store = try Store() }

    // MARK: - Loop principal (newline-delimited JSON por stdio)

    func run() throws {
        log("servidor MCP listo (stdio)")
        while let line = readLine(strippingNewline: true) {
            if line.isEmpty { continue }
            guard let data = line.data(using: .utf8),
                  let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else {
                send(error: -32700, message: "parse error", id: nil); continue
            }
            handle(msg)
        }
    }

    private func handle(_ msg: [String: Any]) {
        let method = msg["method"] as? String ?? ""
        let id = msg["id"]   // ausente => es una notificación (no se responde)
        let params = msg["params"] as? [String: Any] ?? [:]

        switch method {
        case "initialize":
            let clientProto = params["protocolVersion"] as? String ?? defaultProtocol
            send(result: [
                "protocolVersion": clientProto,
                "capabilities": ["tools": [:]],
                "serverInfo": ["name": "whatsappdm", "version": serverVersion],
            ], id: id)

        case "notifications/initialized", "notifications/cancelled":
            break  // notificación: sin respuesta

        case "ping":
            send(result: [:], id: id)

        case "tools/list":
            send(result: ["tools": Tools.definitions], id: id)

        case "tools/call":
            let name = params["name"] as? String ?? ""
            let args = params["arguments"] as? [String: Any] ?? [:]
            callTool(name: name, args: args, id: id)

        default:
            if id != nil { send(error: -32601, message: "método no soportado: \(method)", id: id) }
        }
    }

    // MARK: - Tools

    private func callTool(name: String, args: [String: Any], id: Any?) {
        func intArg(_ k: String, _ def: Int) -> Int {
            if let n = args[k] as? Int { return n }
            if let n = args[k] as? Double { return Int(n) }
            if let s = args[k] as? String, let n = Int(s) { return n }
            return def
        }
        do {
            let payload: Any
            switch name {
            case "buscar_mensajes":
                let q = (args["query"] as? String) ?? ""
                payload = try store.searchMessages(query: q, limit: intArg("limit", 20))
            case "listar_eventos":
                payload = try store.listEvents(since: args["desde"] as? String, limit: intArg("limit", 50))
            case "estado":
                payload = try store.stats()
            default:
                send(error: -32602, message: "tool desconocida: \(name)", id: id); return
            }
            let json = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            let text = String(data: json, encoding: .utf8) ?? "[]"
            send(result: ["content": [["type": "text", "text": text]]], id: id)
        } catch {
            // Error de la tool: se devuelve como contenido con isError (convención MCP).
            send(result: [
                "content": [["type": "text", "text": "error: \(error)"]],
                "isError": true,
            ], id: id)
        }
    }

    // MARK: - Envío JSON-RPC

    private func send(result: Any, id: Any?) {
        guard let id else { return }  // no responder a notificaciones
        write(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private func send(error code: Int, message: String, id: Any?) {
        write(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": code, "message": message]])
    }

    private func write(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        var line = data
        line.append(0x0A)  // '\n' — mensajes delimitados por salto de línea
        FileHandle.standardOutput.write(line)
    }

    private func log(_ s: String) {
        FileHandle.standardError.write(Data("[whatsappdm mcp] \(s)\n".utf8))
    }
}

/// Definiciones de las tools (JSON Schema) expuestas por el MCP.
enum Tools {
    static var definitions: [[String: Any]] { [
        [
            "name": "buscar_mensajes",
            "description": "Busca texto en los mensajes guardados (incluye OCR de imágenes). Solo la base propia.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "query": ["type": "string", "description": "Texto a buscar"],
                    "limit": ["type": "integer", "description": "Máximo de resultados (default 20)"],
                ],
                "required": ["query"],
            ],
        ],
        [
            "name": "listar_eventos",
            "description": "Lista eventos de calendario extraídos (turnos, reuniones, citas). Opcional 'desde' (ISO-8601) filtra por fecha de inicio.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "desde": ["type": "string", "description": "Fecha ISO-8601; solo eventos cuyo inicio es >= a esta"],
                    "limit": ["type": "integer", "description": "Máximo de resultados (default 50)"],
                ],
            ],
        ],
        [
            "name": "estado",
            "description": "Resumen de la base propia: cantidad de mensajes, eventos, pendientes y cursor.",
            "inputSchema": ["type": "object", "properties": [:]],
        ],
    ] }
}
