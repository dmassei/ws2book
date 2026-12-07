import Foundation

/// Evento estructurado extraído de un mensaje candidato.
struct ExtractedEvent {
    var title: String?
    var startsAt: Date?
    var endsAt: Date?
    var location: String?
    var confidence: Double
    var source: String   // "heuristica" | "llm"
}

/// Etapa 2 del pipeline: convierte un candidato en evento estructurado.
protocol EventExtractor {
    func extract(text: String, now: Date) async -> ExtractedEvent?
}

/// Stub por ahora: deja el enganche listo para el LLM (Claude) sin implementarlo.
/// La decisión fue heurística + LLM; acá va la llamada al modelo en la próxima etapa.
struct LLMEventExtractor: EventExtractor {
    func extract(text: String, now: Date) async -> ExtractedEvent? {
        // TODO(fase inteligencia): llamar a Claude con un prompt de extracción
        // estructurada (title/starts_at/ends_at/location) y parsear la respuesta.
        // Clave de API via env (ANTHROPIC_API_KEY), nunca hardcodeada.
        return nil
    }
}
