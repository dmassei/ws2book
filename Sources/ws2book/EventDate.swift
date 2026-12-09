import Foundation

/// Corrige un error típico del LLM al resolver fechas relativas sin año: a veces
/// empuja el evento ~un año adelante (p. ej. "viernes 26 de noviembre" dicho el
/// 24/11/2026 lo resuelve a 2027). Si el evento cae ~un año o más después del
/// mensaje, es casi seguro que es del mismo ciclo: se le resta(n) año(s) hasta
/// dejarlo en una ventana razonable respecto de la fecha del mensaje.
enum EventDate {
    /// Umbral: más de ~10 meses por delante del mensaje se considera año inflado.
    private static let maxDaysAhead = 300.0

    // Computados (no stored static) para no chocar con la concurrencia estricta de Swift 6.
    private static var parser: ISO8601DateFormatter {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }
    private static var parserFrac: ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }
    private static var printer: ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires")
        f.formatOptions = [.withInternetDateTime]
        return f
    }
    private static var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires")!
        return c
    }

    static func parse(_ iso: String?) -> Date? {
        guard let iso else { return nil }
        return parser.date(from: iso) ?? parserFrac.date(from: iso)
    }

    /// Devuelve (start, end) corregidos. Si no hay nada que corregir, los valores
    /// originales (y el string original de start, byte a byte, para detectar cambios).
    static func correctYear(startISO: String?, endISO: String?, messageDate: Date)
        -> (start: String?, end: String?)
    {
        guard let startISO, var start = parse(startISO) else { return (startISO, endISO) }
        var shifted = 0
        while start.timeIntervalSince(messageDate) >= maxDaysAhead * 86_400, shifted < 3 {
            guard let back = cal.date(byAdding: .year, value: -1, to: start) else { break }
            start = back; shifted += 1
        }
        guard shifted > 0 else { return (startISO, endISO) }

        var newEnd = endISO
        if let endISO, let end = parse(endISO),
           let backEnd = cal.date(byAdding: .year, value: -shifted, to: end) {
            newEnd = printer.string(from: backEnd)
        }
        return (printer.string(from: start), newEnd)
    }
}
