import Foundation
import EventKit

/// Agrega eventos al Calendario de Apple vía EventKit.
/// Necesita NSCalendarsUsageDescription (y en macOS 14+ Full Access) en el Info.plist
/// del .app; por eso la UI se empaqueta como bundle.
enum CalendarService {
    enum CalError: Error, CustomStringConvertible {
        case denied, noCalendar, badDate
        var description: String {
            switch self {
            case .denied: return "permiso de Calendario denegado"
            case .noCalendar: return "no hay calendario por defecto"
            case .badDate: return "fecha de inicio inválida"
            }
        }
    }

    private static func parse(_ iso: String?) -> Date? {
        guard let iso else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: iso)
    }

    private static func requestAccess(_ store: EKEventStore) async throws {
        let granted: Bool
        if #available(macOS 14.0, *) {
            granted = try await store.requestFullAccessToEvents()
        } else {
            granted = try await withCheckedThrowingContinuation { cont in
                store.requestAccess(to: .event) { ok, err in
                    if let err { cont.resume(throwing: err) } else { cont.resume(returning: ok) }
                }
            }
        }
        if !granted { throw CalError.denied }
    }

    /// Agrega un evento desde fechas ya resueltas (usado por el diálogo de edición).
    static func addEvent(title: String?, start: Date, end: Date?, location: String?) async throws {
        let store = EKEventStore()
        try await requestAccess(store)
        guard let cal = store.defaultCalendarForNewEvents else { throw CalError.noCalendar }

        let ev = EKEvent(eventStore: store)
        ev.title = (title?.isEmpty == false ? title! : "Evento (WhatsApp)")
        ev.startDate = start
        ev.endDate = end ?? start.addingTimeInterval(3600)
        ev.location = location
        ev.calendar = cal
        try store.save(ev, span: .thisEvent)
    }

    /// Agrega un evento desde strings ISO. endISO opcional (si falta, dura 1 hora).
    static func addEvent(title: String?, startISO: String?, endISO: String?, location: String?) async throws {
        guard let start = parse(startISO) else { throw CalError.badDate }
        try await addEvent(title: title, start: start, end: parse(endISO), location: location)
    }

    /// Parseo público para prefills de la UI.
    static func date(fromISO iso: String?) -> Date? { parse(iso) }
}
