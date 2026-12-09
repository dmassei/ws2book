import Foundation

/// Cliente local de Ollama (http://localhost:11434). Gratis y privado: los mensajes
/// no salen de la Mac. Usa /api/chat con salida forzada a JSON por esquema.
final class OllamaClient: LLMClient {
    enum ClientError: Error, CustomStringConvertible {
        case http(Int, String), badResponse(String), connection(String)
        var description: String {
            switch self {
            case .http(let c, let m): return "Ollama HTTP \(c): \(m)"
            case .badResponse(let m): return "Ollama respuesta inesperada: \(m)"
            case .connection(let m): return "Ollama no responde (\(m)). ¿Está corriendo 'ollama serve'?"
            }
        }
    }

    private let model: String
    private let endpoint: URL
    private let session: URLSession
    /// Esquema JSON que se le exige a la salida (structured output de Ollama).
    var format: [String: Any]? = nil

    init() {
        // 3b-instruct por defecto: rápido para extracción masiva. Para más calidad:
        // WS2BOOK_MODEL=qwen2.5:7b
        self.model = ProcessInfo.processInfo.environment["WS2BOOK_MODEL"] ?? "qwen2.5:3b-instruct"
        let base = ProcessInfo.processInfo.environment["WS2BOOK_OLLAMA_URL"] ?? "http://localhost:11434"
        self.endpoint = URL(string: "\(base)/api/chat")!
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 120   // modelos locales pueden tardar unos segundos
        self.session = URLSession(configuration: cfg)
    }

    func complete(system: String, user: String) throws -> String {
        var body: [String: Any] = [
            "model": model,
            "stream": false,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user],
            ],
            "options": ["temperature": 0],
        ]
        // Forzar JSON: esquema si se dio, si no "json" a secas.
        body["format"] = format ?? "json"

        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let sem = DispatchSemaphore(value: 0)
        var data: Data?; var response: URLResponse?; var err: Error?
        session.dataTask(with: req) { d, r, e in
            data = d; response = r; err = e; sem.signal()
        }.resume()
        sem.wait()

        if let err { throw ClientError.connection(err.localizedDescription) }
        guard let http = response as? HTTPURLResponse, let data else {
            throw ClientError.connection("sin respuesta")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ClientError.http(http.statusCode, String((String(data: data, encoding: .utf8) ?? "").prefix(300)))
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = json["message"] as? [String: Any],
              let content = message["content"] as? String
        else { throw ClientError.badResponse("falta message.content") }
        return content
    }
}
