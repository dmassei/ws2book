import Foundation
import SwiftUI
import AppKit
import EventKit

// Helpers para leer los diccionarios que devuelve Store (Int64/Double/String/NSNull).
private func s(_ v: Any?) -> String? { v as? String }
private func i(_ v: Any?) -> Int64 { (v as? Int64) ?? 0 }
private func d(_ v: Any?) -> Double { (v as? Double) ?? 0 }

struct ChatRow: Identifiable {
    let id: Int64        // Z_PK
    let name: String
    let isGroup: Bool
    let count: Int64
    var selected: Bool
}

@MainActor
final class ChatsVM: ObservableObject {
    @Published var rows: [ChatRow] = []
    @Published var error: String?
    @Published var saved = false

    func load() {
        error = nil; saved = false
        do {
            let chats = try SourceDB().listChats()
                .sorted { $0.messageCount > $1.messageCount }   // por frecuencia de uso
            let wl = Set(Whitelist.load().chatPKs)
            rows = chats.map { ChatRow(id: $0.pk, name: $0.partnerName,
                                       isGroup: $0.isGroup, count: $0.messageCount,
                                       selected: wl.contains($0.pk)) }
        } catch { self.error = "\(error)" }
    }

    func save() {
        do {
            var wl = Whitelist()
            wl.includeAll = false
            wl.chatPKs = rows.filter { $0.selected }.map { $0.id }
            try wl.save()
            saved = true
        } catch { self.error = "\(error)" }
    }

    /// Cambia la selección de un chat y persiste (quitar desde el panel).
    func setSelected(_ id: Int64, _ on: Bool) {
        guard let idx = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[idx].selected = on
        save()
    }
}

/// Chequea permisos de macOS y ofrece abrir Ajustes. Para que un usuario no técnico
/// entienda por qué no ve nada en vez de toparse con una ventana vacía.
@MainActor
final class PermissionsVM: ObservableObject {
    @Published var needsDiskAccess = false
    @Published var calendarDenied = false

    func check() {
        // En desarrollo (base de prueba vía WS2BOOK_SOURCE) no exigimos Full Disk Access.
        let devSource = ProcessInfo.processInfo.environment["WS2BOOK_SOURCE"] != nil
        Task.detached {
            let ok = devSource ? true : SourceDB.isAccessible()
            await MainActor.run { self.needsDiskAccess = !ok }
        }
        let st = EKEventStore.authorizationStatus(for: .event)
        calendarDenied = (st == .denied || st == .restricted)
    }

    func openDiskAccessSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
    }
    func openCalendarSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
    }
    private func open(_ s: String) {
        if let u = URL(string: s) { NSWorkspace.shared.open(u) }
    }
}

@MainActor
final class ContextVM: ObservableObject {
    @Published var messages: [ContextMessage] = []
    @Published var error: String?
    @Published var summary: String?
    @Published var summarizing = false
    @Published var summaryError: String?

    func load(sourcePK: Int64) {
        error = nil; summary = nil; summaryError = nil
        do { messages = try SourceDB().contextMessages(aroundPK: sourcePK) }
        catch { self.error = "\(error)"; messages = [] }
    }

    /// Resumen por LLM (Ollama por defecto) del evento usando el contexto. On-demand.
    func summarize(anchor: String) {
        guard !messages.isEmpty else { return }
        summarizing = true; summary = nil; summaryError = nil
        let lines = messages.map {
            "\($0.isAnchor ? "» " : "")\($0.sender.isEmpty ? "?" : $0.sender): \($0.text)"
        }.joined(separator: "\n")
        Task.detached {
            do {
                let client = try LLMProvider.make()
                let sys = """
                Resumís conversaciones de WhatsApp en español rioplatense. Te paso el hilo de \
                charla de un tema (recortado para que arranque donde empieza el tema); el \
                mensaje del evento va marcado con ». En 1-2 frases explicá de qué se trata el \
                evento, con fecha/hora/lugar si surgen, y si está confirmado o es tentativo, \
                para ayudar a decidir si es un evento real para agendar o ruido. \
                Respondé SOLO JSON: {"resumen":"..."}.
                """
                let user = "Evento: \(anchor)\n\nConversación:\n\(lines)"
                let raw = try client.complete(system: sys, user: user)
                let text = ContextVM.parseResumen(raw) ?? raw
                await MainActor.run { self.summary = text; self.summarizing = false }
            } catch {
                await MainActor.run { self.summaryError = "\(error)"; self.summarizing = false }
            }
        }
    }

    nonisolated private static func parseResumen(_ raw: String) -> String? {
        guard let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}") else { return nil }
        let s = String(raw[a...b])
        guard let d = s.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return o["resumen"] as? String
    }
}

struct EventRow: Identifiable {
    let id: Int64
    let title: String
    let startISO: String?
    let endISO: String?
    let location: String?
    let chat: String
    let sender: String?
    let sourcePK: Int64
    let stanzaID: String
    let msgDateISO: String?
    let source: String?
    let confidence: Double
    let msgText: String?       // texto del mensaje (nil si es imagen)
    let ocrText: String?       // texto OCR del flyer (si aplica)
    let mediaPath: String?     // ruta relativa del adjunto (flyer), si aplica
    var approved: Bool
    var addedToCalendar: Bool
    // Duplicados colapsados: cuántas copias más hay (mismo evento en otros chats) y dónde.
    var duplicateCount: Int = 0
    var alsoInChats: [String] = []

    /// Texto "también en …" cuando este evento llegó por varios chats.
    var duplicatesText: String? {
        guard duplicateCount > 0 else { return nil }
        if alsoInChats.isEmpty {
            return Loc.t("Also in \(duplicateCount) more messages",
                         "También en otros \(duplicateCount) mensajes")
        }
        let shown = alsoInChats.prefix(2).joined(separator: ", ")
        let extra = alsoInChats.count > 2 ? " +\(alsoInChats.count - 2)" : ""
        return Loc.t("Also in: \(shown)\(extra)", "También en: \(shown)\(extra)")
    }

    private static func fmt(_ iso: String?, _ pattern: String) -> String? {
        guard let iso else { return nil }
        let p = ISO8601DateFormatter(); p.formatOptions = [.withInternetDateTime]
        guard let date = p.date(from: iso) else { return iso }
        let f = DateFormatter(); f.locale = Loc.displayLocale; f.dateFormat = pattern
        return f.string(from: date)
    }

    var startDisplay: String { EventRow.fmt(startISO, "EEE d MMM yyyy · HH:mm") ?? Loc.t("no date", "sin fecha") }
    var endDisplay: String? { EventRow.fmt(endISO, "HH:mm") }
    var msgDateDisplay: String? { EventRow.fmt(msgDateISO, "d MMM yyyy") }
    var isFromImage: Bool { (mediaPath?.isEmpty == false) || ((ocrText?.isEmpty == false) && (msgText?.isEmpty != false)) }
    var evidence: String { (msgText?.isEmpty == false ? msgText : ocrText) ?? "" }

    // Títulos pobres que conviene enriquecer con el nombre del chat.
    private static let genericTitles: Set<String> = [
        "reunión", "reunion", "confirmación", "confirmacion", "turno", "cita",
        "evento", "llamado", "llamada", "junta", "entrega", "pago",
    ]
    var isGenericTitle: Bool {
        title.split(separator: " ").count <= 1 || EventRow.genericTitles.contains(title.lowercased())
    }
    /// Título "preview" que efectivamente se agenda: enriquecido con el chat si es pobre.
    var scheduleTitle: String {
        isGenericTitle && !chat.isEmpty ? "\(title) — \(chat)" : title
    }

    var whenText: String { startDisplay + (endDisplay.map { " – \($0)" } ?? "") }
    var originText: String {
        var p = [chat]
        if let s = sender, !s.isEmpty { p.append(s) }
        if let d = msgDateDisplay { p.append(d) }
        return p.joined(separator: " · ")
    }
}

@MainActor
final class EventsVM: ObservableObject {
    @Published var rows: [EventRow] = []
    @Published var showPast = false      // historial corto (últimos 7 días)
    @Published var hideScheduled = false // ocultar los que ya están en el Calendario
    @Published var error: String?
    @Published var notice: String?
    @Published var busy = false
    @Published var status: String?       // progreso durante refresh

    /// Corte: por defecto "ahora" (solo próximos); con showPast, N días atrás
    /// (WS2BOOK_PAST_DAYS, default 7).
    private var sinceISO: String {
        let days = Double(ProcessInfo.processInfo.environment["WS2BOOK_PAST_DAYS"] ?? "7") ?? 7
        let cutoff = showPast ? Date().addingTimeInterval(-days * 86_400) : Date()
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(identifier: "America/Argentina/Buenos_Aires")
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: cutoff)
    }

    func load() {
        error = nil
        do {
            let store = try Store()
            var all = try store.listEvents(since: sinceISO, limit: 500).map { r in
                EventRow(
                    id: i(r["id"]),
                    title: s(r["title"]) ?? Loc.t("(untitled)", "(sin título)"),
                    startISO: s(r["starts_at"]),
                    endISO: s(r["ends_at"]),
                    location: s(r["location"]),
                    chat: s(r["chat"]) ?? "",
                    sender: s(r["sender"]),
                    sourcePK: i(r["source_pk"]),
                    stanzaID: s(r["stanza_id"]) ?? "",
                    msgDateISO: s(r["fecha_mensaje"]),
                    source: s(r["source"]),
                    confidence: d(r["confidence"]),
                    msgText: s(r["texto_msg"]),
                    ocrText: s(r["ocr"]),
                    mediaPath: s(r["media_path"]),
                    approved: i(r["approved"]) == 1,
                    addedToCalendar: i(r["added_to_calendar"]) == 1)
            }
            all = EventsVM.collapseDuplicates(all)
            if hideScheduled { all.removeAll { $0.addedToCalendar } }
            rows = all
        } catch { self.error = "\(error)" }
    }

    func setShowPast(_ on: Bool) { showPast = on; load() }
    func setHideScheduled(_ on: Bool) { hideScheduled = on; load() }

    // MARK: - Dedupe (mismo evento llegado por varios chats)

    /// Colapsa eventos que son el mismo (título normalizado + mismo día de inicio).
    /// Representante: el que ya esté agendado, si no el de mayor confianza. Los demás
    /// se resumen en `duplicateCount` / `alsoInChats`. Conserva el orden de entrada
    /// (que viene por fecha de inicio ascendente).
    static func collapseDuplicates(_ events: [EventRow]) -> [EventRow] {
        var groups: [String: [EventRow]] = [:]
        var order: [String] = []
        for e in events {
            let key = dedupKey(e) ?? "uniq:\(e.id)"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(e)
        }
        var out: [EventRow] = []
        for key in order {
            let g = groups[key]!
            if g.count == 1 { out.append(g[0]); continue }
            let sorted = g.sorted { a, b in
                if a.addedToCalendar != b.addedToCalendar { return a.addedToCalendar }
                if a.confidence != b.confidence { return a.confidence > b.confidence }
                return a.id < b.id
            }
            var rep = sorted[0]
            var chats: [String] = []
            for o in sorted.dropFirst() where !o.chat.isEmpty && o.chat != rep.chat && !chats.contains(o.chat) {
                chats.append(o.chat)
            }
            rep.duplicateCount = g.count - 1
            rep.alsoInChats = chats
            out.append(rep)
        }
        return out
    }

    /// Clave de deduplicación: título normalizado + día de inicio. nil si no hay fecha
    /// o título (esos no se agrupan, para no fusionar cosas distintas sin señal).
    private static func dedupKey(_ e: EventRow) -> String? {
        guard let iso = e.startISO, let day = iso.split(separator: "T").first else { return nil }
        let t = normalizeTitle(e.title)
        guard !t.isEmpty else { return nil }
        return "\(t)|\(day)"
    }

    private static func normalizeTitle(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive],
                               locale: Locale(identifier: "es"))
        let scalars = folded.unicodeScalars.map {
            CharacterSet.alphanumerics.contains($0) ? Character($0) : " "
        }
        return String(scalars).split(separator: " ").joined(separator: " ")
    }

    /// Actualizar = sincronizar + recargar. Escanea incrementalmente (desde el último
    /// punto) y luego DRENA toda la cola de candidatos pendientes con el LLM (por lotes,
    /// de lo más reciente a lo más viejo), recargando la lista a medida que aparecen
    /// eventos. Así un evento próximo no queda atrás de un backlog de otros chats.
    func refresh() {
        guard !busy else { return }
        busy = true; status = Loc.t("Scanning messages…", "Escaneando mensajes…"); error = nil; notice = nil
        Task.detached {
            do {
                let svc = try Service()
                let s = try svc.scanOnce()

                // Total a analizar en esta corrida (incluye lo que ya estaba pendiente).
                var remaining = (try? Store().pendingCount()) ?? 0
                var totalEvents = 0
                let batch = 40
                while remaining > 0 {
                    let done = totalEvents  // para no recalcular
                    await MainActor.run {
                        self.status = Loc.t("Analyzing with AI… (\(done) events · \(remaining) left)",
                                            "Analizando con IA… (\(done) eventos · quedan \(remaining))")
                    }
                    let e = try svc.extractPending(limit: batch)
                    if e.processed == 0 { break }   // nada más que procesar
                    totalEvents += e.events
                    remaining = (try? Store().pendingCount()) ?? 0
                    // Recarga incremental: los eventos nuevos van apareciendo.
                    await MainActor.run { self.load() }
                }

                let evFound = totalEvents
                let saved = s.saved
                await MainActor.run {
                    self.busy = false; self.status = nil
                    self.load()
                    self.notice = Loc.t("\(saved) new candidates · \(evFound) events",
                                        "\(saved) candidatos nuevos · \(evFound) eventos")
                }
            } catch {
                await MainActor.run { self.busy = false; self.status = nil; self.load(); self.error = "\(error)" }
            }
        }
    }

    /// Descarta un evento (persistente): no vuelve a aparecer en futuras corridas.
    func dismiss(_ row: EventRow) {
        do { try Store().dismissEvent(eventID: row.id); rows.removeAll { $0.id == row.id } }
        catch { self.error = "\(error)" }
    }

    func addToCalendar(_ row: EventRow) {
        notice = nil; error = nil
        Task {
            do {
                let existed = try await CalendarService.addEvent(
                    title: row.scheduleTitle, startISO: row.startISO,
                    endISO: row.endISO, location: row.location, key: row.stanzaID)
                try Store().markAddedToCalendar(eventID: row.id)
                if hideScheduled {
                    rows.removeAll { $0.id == row.id }
                } else if let idx = rows.firstIndex(where: { $0.id == row.id }) {
                    rows[idx].addedToCalendar = true
                }
                notice = existed ? Loc.t("Already in Calendar: \(row.scheduleTitle)",
                                         "Ya estaba en el Calendario: \(row.scheduleTitle)")
                                 : Loc.t("Added to Calendar: \(row.scheduleTitle)",
                                         "Agregado al Calendario: \(row.scheduleTitle)")
            } catch { self.error = Loc.t("Calendar: \(error)", "Calendario: \(error)") }
        }
    }

    /// Agenda con datos editados en el diálogo.
    func addToCalendarEdited(id: Int64, title: String, start: Date, end: Date?, location: String?) {
        notice = nil; error = nil
        Task {
            do {
                let key = rows.first(where: { $0.id == id })?.stanzaID ?? ""
                let existed = try await CalendarService.addEvent(
                    title: title, start: start, end: end, location: location, key: key)
                try Store().markAddedToCalendar(eventID: id)
                if hideScheduled {
                    rows.removeAll { $0.id == id }
                } else if let idx = rows.firstIndex(where: { $0.id == id }) {
                    rows[idx].addedToCalendar = true
                }
                notice = existed ? Loc.t("Already in Calendar: \(title)",
                                         "Ya estaba en el Calendario: \(title)")
                                 : Loc.t("Added to Calendar: \(title)",
                                         "Agregado al Calendario: \(title)")
            } catch { self.error = Loc.t("Calendar: \(error)", "Calendario: \(error)") }
        }
    }
}
