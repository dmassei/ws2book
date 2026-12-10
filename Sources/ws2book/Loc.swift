import Foundation

/// Localización liviana (sin .strings ni dependencias): elige inglés o español según
/// el idioma del sistema. El inglés es la base; el español se usa si el Mac está en
/// español. Nota: el prompt del LLM queda SIEMPRE en es-AR (los mensajes son en español
/// independientemente del idioma de la interfaz).
enum Loc {
    static var isSpanish: Bool {
        (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("es")
    }

    /// Devuelve la cadena en el idioma del sistema. `en` primero (base), `es` si aplica.
    static func t(_ en: String, _ es: String) -> String { isSpanish ? es : en }

    /// Locale para formatear fechas visibles (sigue el idioma del sistema).
    static var displayLocale: Locale { Locale.autoupdatingCurrent }
}
