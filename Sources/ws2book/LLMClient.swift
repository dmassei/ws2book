import Foundation

/// Abstracción de un LLM de chat: recibe system + un turno de usuario, devuelve texto.
protocol LLMClient {
    func complete(system: String, user: String) throws -> String
}

/// Selección de proveedor por entorno.
/// WS2BOOK_PROVIDER = "ollama" (default, local y gratis) | "anthropic"
enum LLMProvider {
    static func make() throws -> LLMClient {
        let provider = ProcessInfo.processInfo.environment["WS2BOOK_PROVIDER"]?.lowercased() ?? "ollama"
        switch provider {
        case "anthropic": return try AnthropicClient()
        default: return OllamaClient()
        }
    }
}
