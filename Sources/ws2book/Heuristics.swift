import Foundation

/// Etapa 1 del pipeline de eventos: reglas baratas que marcan candidatos.
/// Más fina que antes: exige una SEÑAL TEMPORAL (fecha/hora/día/mes) o una
/// palabra fuerte de agendamiento/vencimiento. Así baja el ruido antes del LLM.
enum Heuristics {
    // Señales temporales en palabras (días, meses, relativos).
    private static let temporal: [String] = [
        "hoy", "mañana", "manana", "pasado mañana", "pasado manana",
        "lunes", "martes", "miércoles", "miercoles", "jueves", "viernes",
        "sábado", "sabado", "domingo",
        "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio",
        "agosto", "septiembre", "setiembre", "octubre", "noviembre", "diciembre",
    ]

    // Palabras fuertes de agendamiento / vencimiento (suelen implicar una fecha).
    private static let scheduling: [String] = [
        "turno", "cita", "reunión", "reunion", "agendar", "agenda",
        "convocatoria", "inscripción", "inscripcion", "inscribí", "inscribite",
        "vencimiento", "vence", "fecha límite", "fecha limite", "plazo", "cierre",
        "jornada", "taller", "charla", "seminario", "webinar",
        "capacitación", "capacitacion",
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

    /// Candidato si tiene señal temporal (patrón de fecha/hora, día o mes) o una
    /// palabra fuerte de agendamiento.
    static func isEventCandidate(_ text: String?) -> Bool {
        guard let t = text, !t.isEmpty else { return false }
        let lower = t.lowercased()
        let range = NSRange(t.startIndex..<t.endIndex, in: t)
        if patterns.contains(where: { $0.firstMatch(in: t, range: range) != nil }) { return true }
        if temporal.contains(where: { lower.contains($0) }) { return true }
        if scheduling.contains(where: { lower.contains($0) }) { return true }
        return false
    }

    /// Un mensaje importa si es texto candidato o una imagen (flyer) cuyo OCR lo es.
    static func isImportant(_ m: SourceMessage, ocrText: String?) -> Bool {
        if m.type == MessageType.image.rawValue { return isEventCandidate(ocrText) }
        if m.type == MessageType.text.rawValue { return isEventCandidate(m.text) }
        return false
    }
}
