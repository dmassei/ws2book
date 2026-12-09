import Foundation

/// Evento estructurado extraído de un mensaje candidato.
/// Las fechas se guardan como strings ISO-8601 (con offset -03:00) tal como las da el modelo.
struct ExtractedEvent {
    var title: String?
    var startsAt: String?
    var endsAt: String?
    var location: String?
    var confidence: Double
    var source: String   // "heuristica" | "llm"
}

/// Etapa 2 del pipeline: convierte un candidato en evento estructurado.
protocol EventExtractor {
    func extract(text: String, now: Date) -> ExtractedEvent?
}

/// Extractor con LLM (Claude). Etapa 2 del pipeline heurística + LLM.
struct LLMEventExtractor: EventExtractor {
    let client: LLMClient
    /// Umbral mínimo de confianza para quedarse con el evento.
    let minConfidence: Double

    private func nowString(_ now: Date) -> String {
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires")
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: now)
    }

    private var system: String {
        """
        Sos un extractor de eventos de calendario a partir de mensajes de WhatsApp en \
        español rioplatense. Zona horaria: America/Argentina/Buenos_Aires (offset -03:00).

        Dado el texto de UN mensaje, decidí si contiene un evento concreto y agendable \
        (turno médico, reunión, cita, vencimiento con fecha, viaje, fiesta, partido, \
        entrega con fecha/hora). Mensajes vagos, saludos o charla sin fecha NO son eventos.

        Resolvé fechas relativas ("mañana", "el viernes", "pasado") respecto del momento \
        actual que te paso en el mensaje. Si falta el año, asumí el próximo que tenga sentido.

        Respondé ÚNICAMENTE con un objeto JSON válido, sin texto adicional ni markdown, \
        con exactamente estas claves:
        {
          "is_event": boolean,
          "title": string|null,          // título corto del evento
          "starts_at": string|null,      // ISO-8601 con offset, ej "2026-12-10T15:30:00-03:00"
          "ends_at": string|null,        // ISO-8601 o null si no se sabe
          "location": string|null,
          "confidence": number           // 0..1, qué tan seguro estás de que es un evento
        }
        Si no es un evento, devolvé is_event=false y el resto en null/0.
        """
    }

    func extract(text: String, now: Date) -> ExtractedEvent? {
        let userMsg = "Momento actual: \(nowString(now))\n\nMensaje:\n\(text)"
        let raw: String
        do {
            raw = try client.complete(system: system, user: userMsg)
        } catch {
            FileHandle.standardError.write(Data("[ws2book] extractor error: \(error)\n".utf8))
            return nil
        }

        // Robustez: quitar posibles ```json ... ``` y aislar el objeto {...}.
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}") {
            s = String(s[a...b])
        }
        guard let data = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        let isEvent = (obj["is_event"] as? Bool) ?? false
        let confidence = (obj["confidence"] as? Double) ?? 0
        guard isEvent, confidence >= minConfidence else { return nil }

        func str(_ k: String) -> String? {
            guard let v = obj[k] as? String, !v.isEmpty else { return nil }
            return v
        }
        // Corregir el "+1 año" que a veces mete el modelo al resolver fechas relativas.
        let (start, end) = EventDate.correctYear(
            startISO: str("starts_at"), endISO: str("ends_at"), messageDate: now)
        return ExtractedEvent(
            title: str("title"),
            startsAt: start,
            endsAt: end,
            location: str("location"),
            confidence: confidence,
            source: "llm"
        )
    }
}
