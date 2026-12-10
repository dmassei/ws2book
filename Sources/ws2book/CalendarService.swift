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

    /// Agrega un evento desde fechas ya resueltas. `key` es un id estable (stanza del
    /// mensaje): se graba como marca en el evento y se usa para no duplicar, incluso si
    /// se reseteó la base propia o se reinstaló. Devuelve true si ya existía (no duplicó).
    @discardableResult
    static func addEvent(title: String?, start: Date, end: Date?, location: String?,
                         key: String) async throws -> Bool {
        let store = EKEventStore()
        try await requestAccess(store)
        guard let cal = store.defaultCalendarForNewEvents else { throw CalError.noCalendar }

        let marker = "ws2book:\(key)"
        // ¿ya existe un evento con esta marca cerca de la fecha?
        if !key.isEmpty {
            let from = start.addingTimeInterval(-2 * 86_400)
            let to = (end ?? start).addingTimeInterval(2 * 86_400)
            let pred = store.predicateForEvents(withStart: from, end: to, calendars: nil)
            if store.events(matching: pred).contains(where: { $0.url?.absoluteString == marker }) {
                return true   // ya agendado antes
            }
        }

        let ev = EKEvent(eventStore: store)
        ev.title = (title?.isEmpty == false ? title! : Loc.t("Event (WhatsApp)", "Evento (WhatsApp)"))
        ev.startDate = start
        ev.endDate = end ?? start.addingTimeInterval(3600)
        ev.location = location
        if !key.isEmpty { ev.url = URL(string: marker) }   // marca para dedup
        ev.calendar = cal
        try store.save(ev, span: .thisEvent)
        return false
    }

    /// Agrega un evento desde strings ISO. endISO opcional (si falta, dura 1 hora).
    @discardableResult
    static func addEvent(title: String?, startISO: String?, endISO: String?, location: String?,
                         key: String) async throws -> Bool {
        guard let start = parse(startISO) else { throw CalError.badDate }
        return try await addEvent(title: title, start: start, end: parse(endISO), location: location, key: key)
    }

    /// Parseo público para prefills de la UI.
    static func date(fromISO iso: String?) -> Date? { parse(iso) }
}
