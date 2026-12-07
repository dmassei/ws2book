import Foundation

/// Cliente mínimo de la API de Mensajes de Claude vía HTTP (sin SDK, sin dependencias).
/// Swift no tiene SDK oficial de Anthropic, así que se usa HTTP crudo (URLSession).
final class AnthropicClient: LLMClient {
    /// Conformancia a LLMClient (usa el max_tokens por defecto).
    func complete(system: String, user: String) throws -> String {
        try complete(system: system, user: user, maxTokens: 1024)
    }

    enum ClientError: Error, CustomStringConvertible {
        case noAPIKey
        case http(Int, String)
        case refusal(String)
        case badResponse(String)
        var description: String {
            switch self {
            case .noAPIKey: return "falta ANTHROPIC_API_KEY"
            case .http(let c, let m): return "HTTP \(c): \(m)"
            case .refusal(let cat): return "refusal (\(cat))"
            case .badResponse(let m): return "respuesta inesperada: \(m)"
            }
        }
    }

    private let apiKey: String
    private let model: String
    private let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    private let session: URLSession

    init() throws {
        guard let key = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !key.isEmpty else {
            throw ClientError.noAPIKey
        }
        self.apiKey = key
        // Modelo configurable. Default: claude-opus-5-5. Para extracción masiva
        // conviene claude-haiku-5-5 (mucho más barato): WHATSAPPDM_MODEL=claude-haiku-5-5
        self.model = ProcessInfo.processInfo.environment["WHATSAPPDM_MODEL"] ?? "claude-opus-5-5"
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 60
        self.session = URLSession(configuration: cfg)
    }

    /// Envía un mensaje simple (system + un turno de usuario) y devuelve el primer bloque de texto.
    func complete(system: String, user: String, maxTokens: Int = 1024) throws -> String {
        let body: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "system": system,
            "messages": [["role": "user", "content": user]],
            // Sin temperature/top_p: la versión 2026-10-21 los rechaza (400).
        ]
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        // Llamada síncrona (bloqueante) para encajar en el flujo del servicio.
        let sem = DispatchSemaphore(value: 0)
        var data: Data?; var response: URLResponse?; var err: Error?
        session.dataTask(with: req) { d, r, e in
            data = d; response = r; err = e; sem.signal()
        }.resume()
        sem.wait()

        if let err { throw ClientError.badResponse(err.localizedDescription) }
        guard let http = response as? HTTPURLResponse, let data else {
            throw ClientError.badResponse("sin respuesta")
        }
        guard (200..<300).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? ""
            throw ClientError.http(http.statusCode, String(msg.prefix(300)))
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClientError.badResponse("JSON no es objeto")
        }
        // Clasificador de seguridad: HTTP 200 con stop_reason refusal.
        if let stop = json["stop_reason"] as? String, stop == "refusal" {
            let cat = (json["stop_details"] as? [String: Any])?["category"] as? String ?? "?"
            throw ClientError.refusal(cat)
        }
        // content es un array de bloques; tomar el primer bloque de texto
        // (puede haber bloques thinking vacíos antes).
        let content = json["content"] as? [[String: Any]] ?? []
        for block in content where (block["type"] as? String) == "text" {
            if let t = block["text"] as? String { return t }
        }
        throw ClientError.badResponse("sin bloque de texto")
    }
}
