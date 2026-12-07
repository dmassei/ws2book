import Foundation

/// Etapa 1 del pipeline de eventos: reglas baratas que marcan candidatos.
/// No decide el evento final; solo filtra qué vale la pena pasarle al LLM.
enum Heuristics {
    // Palabras que suelen acompañar a un evento/cita en español rioplatense.
    private static let keywords: [String] = [
        "turno", "cita", "reunión", "reunion", "junta", "hora",
        "mañana", "manana", "pasado", "hoy", "lunes", "martes", "miércoles",
        "miercoles", "jueves", "viernes", "sábado", "sabado", "domingo",
        "a las", "nos vemos", "quedamos", "agenda", "entrada", "evento",
        "fiesta", "cumple", "cumpleaños", "cumpleanos", "partido", "show",
    ]

    // Patrones de fecha/hora: 12/03, 12-03, 14:30, 14hs, 9 am, etc.
    private static let patterns: [NSRegularExpression] = {
        let raws = [
            #"\b\d{1,2}[/-]\d{1,2}(?:[/-]\d{2,4})?\b"#,   // 12/03, 12-03-2026
            #"\b\d{1,2}[:.]\d{2}\b"#,                      // 14:30
            #"\b\d{1,2}\s?(?:hs|h|am|pm)\b"#,              // 14hs, 9 am
        ]
        return raws.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }()

    /// Decide si el texto es candidato a contener un evento.
    static func isEventCandidate(_ text: String?) -> Bool {
        guard let t = text, !t.isEmpty else { return false }
        let lower = t.lowercased()
        if keywords.contains(where: { lower.contains($0) }) { return true }
        let range = NSRange(t.startIndex..<t.endIndex, in: t)
        return patterns.contains { $0.firstMatch(in: t, range: range) != nil }
    }

    /// Un mensaje importa si es texto candidato o una imagen (posible flyer).
    static func isImportant(_ m: SourceMessage, ocrText: String?) -> Bool {
        if m.type == MessageType.image.rawValue {
            // Imagen: importa si el OCR encontró algo con pinta de evento.
            return isEventCandidate(ocrText)
        }
        if m.type == MessageType.text.rawValue {
            return isEventCandidate(m.text)
        }
        return false
    }
}
