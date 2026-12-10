import SwiftUI

/// Vista única de 3 paneles: whitelist (izq) · eventos (centro) · flyer/detalle (der).
struct ContentView: View {
    @StateObject private var eventsVM = EventsVM()
    @StateObject private var perms = PermissionsVM()
    @State private var selectedID: Int64?
    @State private var editingRow: EventRow?

    private var selectedRow: EventRow? { eventsVM.rows.first { $0.id == selectedID } }

    var body: some View {
        VStack(spacing: 0) {
            if perms.needsDiskAccess {
                PermissionBanner(
                    icon: "externaldrive.badge.exclamationmark",
                    text: Loc.t("ws2book needs Full Disk Access to read your WhatsApp chats. "
                            + "Grant it, reopen the app, and tap Retry.",
                        "ws2book necesita Acceso total al disco para leer tus chats de WhatsApp. "
                            + "Activalo, volvé a abrir la app y tocá Reintentar."),
                    primaryTitle: Loc.t("Open Settings", "Abrir Ajustes"), primary: { perms.openDiskAccessSettings() },
                    secondaryTitle: Loc.t("Retry", "Reintentar"), secondary: { perms.check() })
            }
            if perms.calendarDenied {
                PermissionBanner(
                    icon: "calendar.badge.exclamationmark",
                    text: Loc.t("Calendar access is denied, so events can't be scheduled.",
                        "El acceso al Calendario está denegado, así que no se pueden agendar eventos."),
                    primaryTitle: Loc.t("Open Settings", "Abrir Ajustes"), primary: { perms.openCalendarSettings() },
                    secondaryTitle: nil, secondary: nil)
            }
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ChatsView()
                        .frame(width: geo.size.width * 0.27)
                    Divider()
                    EventsListView(vm: eventsVM, selectedID: $selectedID,
                                   onEdit: { editingRow = $0 })
                        .frame(width: geo.size.width * 0.40)
                    Divider()
                    FlyerDetailView(row: selectedRow,
                                    onCalendar: { if let r = selectedRow { eventsVM.addToCalendar(r) } },
                                    onEdit: { if let r = selectedRow { editingRow = r } },
                                    onDismiss: { if let r = selectedRow { eventsVM.dismiss(r); selectedID = nil } })
                }
            }
        }
        .frame(minWidth: 1060, minHeight: 600)
        .onAppear { perms.check() }
        .sheet(item: $editingRow) { row in
            EventEditView(row: row) { title, start, end, location in
                eventsVM.addToCalendarEdited(id: row.id, title: title, start: start, end: end, location: location)
                editingRow = nil
            }
        }
    }
}

/// Aviso prominente de permiso faltante, con acción para abrir Ajustes del sistema.
private struct PermissionBanner: View {
    let icon: String
    let text: String
    let primaryTitle: String
    let primary: () -> Void
    let secondaryTitle: String?
    let secondary: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.title3).foregroundStyle(.orange)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let secondaryTitle, let secondary {
                Button(secondaryTitle, action: secondary).controlSize(.small)
            }
            Button(primaryTitle, action: primary)
                .controlSize(.small).buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color.orange.opacity(0.12))
        .overlay(alignment: .bottom) { Divider() }
    }
}

// MARK: - Chats / whitelist (panel izquierdo)

struct ChatsView: View {
    @StateObject private var vm = ChatsVM()
    @State private var showingPicker = false

    private var selected: [ChatRow] { vm.rows.filter { $0.selected } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("Whitelist", "Lista blanca")).font(.title3.bold())
                    Text(Loc.t("\(selected.count) selected", "\(selected.count) seleccionados")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { showingPicker = true } label: { Label(Loc.t("Edit", "Editar"), systemImage: "slider.horizontal.3") }
                    .controlSize(.small)
            }
            .padding(.horizontal).padding(.top)

            if let error = vm.error { banner(error, color: .red) }

            if selected.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.largeTitle).foregroundStyle(.secondary)
                    Text(Loc.t("No chats in the list", "Sin chats en la lista")).font(.callout).foregroundStyle(.secondary)
                    Text(Loc.t("Tap Edit to choose", "Tocá Editar para elegir")).font(.caption).foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).padding()
            } else {
                List(selected) { row in
                    HStack(spacing: 6) {
                        Image(systemName: row.isGroup ? "person.3.fill" : "person.fill")
                            .foregroundStyle(.secondary).frame(width: 18)
                        Text(row.name).lineLimit(1)
                        Spacer()
                        Text("\(row.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Button { vm.setSelected(row.id, false) } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless).help(Loc.t("Remove from the list", "Quitar de la lista"))
                    }
                }
                .listStyle(.inset)
            }
        }
        .onAppear { vm.load() }
        .sheet(isPresented: $showingPicker) { ChatPickerView(vm: vm) }
    }
}

/// Diálogo con la lista completa de chats (por frecuencia) para tildar cuáles entran.
/// Solo acá se ven todos los nombres; el panel principal muestra solo los elegidos.
private struct ChatPickerView: View {
    @ObservedObject var vm: ChatsVM
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ""

    private var filtered: [Binding<ChatRow>] {
        $vm.rows.filter { filter.isEmpty || $0.wrappedValue.name.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(Loc.t("Choose chats", "Elegir chats")).font(.headline)
                Spacer()
                Text(Loc.t("\(vm.rows.filter { $0.selected }.count) selected",
                           "\(vm.rows.filter { $0.selected }.count) seleccionados"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()

            TextField(Loc.t("Filter…", "Filtrar…"), text: $filter)
                .textFieldStyle(.roundedBorder).padding(.horizontal)

            List {
                ForEach(filtered) { $row in
                    Toggle(isOn: $row.selected) {
                        HStack(spacing: 6) {
                            Image(systemName: row.isGroup ? "person.3.fill" : "person.fill")
                                .foregroundStyle(.secondary).frame(width: 18)
                            Text(row.name).lineLimit(1)
                            Spacer()
                            Text("\(row.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }
            .listStyle(.inset)

            HStack {
                Spacer()
                Button(Loc.t("Done", "Listo")) { vm.save(); dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 460, height: 560)
    }
}

// MARK: - Eventos (panel central)

struct EventsListView: View {
    @ObservedObject var vm: EventsVM
    @Binding var selectedID: Int64?
    let onEdit: (EventRow) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("Events", "Eventos")).font(.title3.bold())
                    Text("\(vm.rows.count) \(vm.showPast ? Loc.t("(incl. last 7 days)", "(incluye últimos 7 días)") : Loc.t("upcoming", "próximos"))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle(Loc.t("Hide scheduled", "Ocultar agendados"), isOn: Binding(
                    get: { vm.hideScheduled }, set: { vm.setHideScheduled($0) }))
                    .toggleStyle(.switch).font(.caption)
                    .help(Loc.t("Hide events already added to Calendar", "Ocultar los eventos que ya agregaste al Calendario"))
                Toggle(Loc.t("Past", "Pasados"), isOn: Binding(
                    get: { vm.showPast }, set: { vm.setShowPast($0) }))
                    .toggleStyle(.switch).font(.caption)
                    .help(Loc.t("Also show recent past events", "Mostrar también eventos recientes del pasado"))
                if vm.busy {
                    ProgressView().controlSize(.small)
                    if let st = vm.status { Text(st).font(.caption).foregroundStyle(.secondary) }
                } else {
                    Button { vm.refresh() } label: { Image(systemName: "arrow.clockwise") }
                        .controlSize(.small).help(Loc.t("Find new events and refresh", "Buscar eventos nuevos y actualizar"))
                }
            }
            .padding(.horizontal).padding(.top)

            if let notice = vm.notice { banner(notice, color: .green) }
            if let error = vm.error { banner(error, color: .red) }

            if vm.rows.isEmpty {
                EmptyEventsView()
            } else {
                List(vm.rows) { row in
                    EventRowView(row: row,
                                 onCalendar: { vm.addToCalendar(row) },
                                 onEdit: { onEdit(row) },
                                 onDismiss: { vm.dismiss(row) })
                        .padding(.vertical, 2)
                        .background(row.id == selectedID
                                    ? Color.accentColor.opacity(0.12) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                        .onTapGesture { selectedID = row.id }
                }
                .listStyle(.inset)
            }
        }
        .onAppear { vm.load() }
    }
}

private struct EventRowView: View {
    let row: EventRow
    let onCalendar: () -> Void
    let onEdit: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.scheduleTitle).font(.headline)
                if row.isFromImage {
                    Image(systemName: "photo").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(row.source ?? "?") · \(row.confidence, specifier: "%.2f")")
                    .font(.caption2.monospacedDigit())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
                    .foregroundStyle(.secondary)
            }
            Label(row.whenText, systemImage: "clock").font(.subheadline)
            if let loc = row.location, !loc.isEmpty {
                Label(loc, systemImage: "mappin.and.ellipse")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Label(row.originText, systemImage: row.isFromImage ? "photo.on.rectangle" : "text.bubble")
                .font(.caption).foregroundStyle(.tertiary)
            if let dup = row.duplicatesText {
                Label(dup, systemImage: "square.on.square")
                    .font(.caption2).foregroundStyle(.orange)
                    .help(Loc.t("The same event arrived from several chats; shown once",
                                "El mismo evento llegó por varios chats; se muestra una sola vez"))
            }

            HStack(spacing: 10) {
                Spacer()
                Button { onDismiss() } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless).controlSize(.small)
                    .help(Loc.t("Dismiss: don't show again", "Descartar: no volver a mostrarlo"))
                CalendarStatus(added: row.addedToCalendar, onAdd: onCalendar, onEdit: onEdit)
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
    }
}

/// Estado compacto de calendario: badge verde si ya está, o dos botones:
/// "Agendar" (directo) y un lápiz para "Editar y agendar".
private struct CalendarStatus: View {
    let added: Bool
    let onAdd: () -> Void
    let onEdit: () -> Void

    var body: some View {
        if added {
            Label(Loc.t("In calendar", "En calendario"), systemImage: "checkmark.seal.fill")
                .font(.caption).foregroundStyle(.green)
        } else {
            HStack(spacing: 6) {
                Button(action: onAdd) { Label(Loc.t("Add", "Agendar"), systemImage: "calendar.badge.plus") }
                    .controlSize(.small)
                Button(action: onEdit) { Image(systemName: "square.and.pencil") }
                    .controlSize(.small).help(Loc.t("Edit and add", "Editar y agendar"))
            }
        }
    }
}

// MARK: - Flyer / detalle (panel derecho)

struct FlyerDetailView: View {
    let row: EventRow?
    let onCalendar: () -> Void
    let onEdit: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        if let row {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    FlyerImageView(mediaPath: row.mediaPath, isFromImage: row.isFromImage)
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.scheduleTitle).font(.title3.bold())
                            if row.scheduleTitle != row.title {
                                Text(Loc.t("LLM inferred: \(row.title)", "LLM infirió: \(row.title)"))
                                    .font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                        Spacer()
                        Button { onDismiss() } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).help(Loc.t("Dismiss: don't show again", "Descartar: no volver a mostrarlo"))
                        CalendarStatus(added: row.addedToCalendar, onAdd: onCalendar, onEdit: onEdit)
                    }
                    detailLine("clock", row.whenText)
                    if let loc = row.location, !loc.isEmpty { detailLine("mappin.and.ellipse", loc) }
                    detailLine(row.isFromImage ? "photo.on.rectangle" : "text.bubble", row.originText)
                    if !row.evidence.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.isFromImage ? Loc.t("Flyer text (OCR)", "Texto del flyer (OCR)") : Loc.t("Message", "Mensaje"))
                                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Text(row.evidence).font(.callout).textSelection(.enabled)
                        }
                    }

                    Divider()
                    Text(Loc.t("Conversation context", "Contexto de la conversación"))
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ContextThreadView(sourcePK: row.sourcePK,
                                      anchor: "\(row.scheduleTitle): \(row.evidence)")
                        .id(row.sourcePK)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "hand.tap").font(.largeTitle).foregroundStyle(.secondary)
                Text(Loc.t("Tap an event", "Tocá un evento")).foregroundStyle(.secondary)
                Text(Loc.t("The flyer and full detail show here", "Acá se ve el flyer y el detalle completo"))
                    .font(.caption).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private func detailLine(_ icon: String, _ text: String) -> some View {
        Label(text, systemImage: icon).font(.subheadline).foregroundStyle(.secondary)
    }
}

/// Muestra el flyer a tamaño "pantalla de celular". Si el archivo no está, placeholder.
private struct FlyerImageView: View {
    let mediaPath: String?
    let isFromImage: Bool

    private var image: NSImage? {
        guard let mediaPath, let url = OCR.resolve(mediaLocalPath: mediaPath) else { return nil }
        return NSImage(contentsOf: url)
    }

    var body: some View {
        if let img = image {
            Image(nsImage: img)
                .resizable().scaledToFit()
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.secondary.opacity(0.25)))
                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
        } else if isFromImage {
            VStack(spacing: 6) {
                Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary)
                Text(Loc.t("Flyer not available in this test copy", "Flyer no disponible en esta copia de prueba"))
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
        }
    }
}

// MARK: - Contexto de la conversación

private struct ContextThreadView: View {
    let sourcePK: Int64
    let anchor: String
    @StateObject private var vm = ContextVM()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            summarySection
            if let e = vm.error {
                Text(Loc.t("Couldn't read the context (Full Disk Access?): \(e)",
                           "No se pudo leer el contexto (¿Full Disk Access?): \(e)"))
                    .font(.caption).foregroundStyle(.secondary)
            } else if vm.messages.isEmpty {
                Text(Loc.t("No context available", "Sin contexto disponible")).font(.caption).foregroundStyle(.tertiary)
            } else {
                ForEach(vm.messages) { ContextBubble(m: $0) }
            }
        }
        .onAppear { vm.load(sourcePK: sourcePK) }
    }

    @ViewBuilder private var summarySection: some View {
        if vm.summarizing {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(Loc.t("Summarizing with AI…", "Resumiendo con IA…")).font(.caption).foregroundStyle(.secondary)
            }
        } else if let s = vm.summary {
            VStack(alignment: .leading, spacing: 4) {
                Label(Loc.t("AI summary", "Resumen IA"), systemImage: "sparkles")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(s).font(.callout).textSelection(.enabled)
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        } else {
            Button { vm.summarize(anchor: anchor) } label: {
                Label(Loc.t("Summarize with AI", "Resumir con IA"), systemImage: "sparkles")
            }
            .controlSize(.small).disabled(vm.messages.isEmpty)
        }
        if let e = vm.summaryError {
            Text(Loc.t("Summary: \(e)", "Resumen: \(e)")).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ContextBubble: View {
    let m: ContextMessage

    private var bubbleColor: Color {
        m.isAnchor ? Color.accentColor.opacity(0.18)
            : (m.isFromMe ? Color.blue.opacity(0.12) : Color.secondary.opacity(0.10))
    }

    var body: some View {
        HStack {
            if m.isFromMe { Spacer(minLength: 24) }
            VStack(alignment: m.isFromMe ? .trailing : .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if !m.sender.isEmpty {
                        Text(m.sender).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    Text(m.timeDisplay).font(.caption2).foregroundStyle(.tertiary)
                    if m.isAnchor {
                        Text(Loc.t("event", "evento")).font(.caption2.bold())
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Color.accentColor, in: Capsule()).foregroundStyle(.white)
                    }
                }
                Text(m.text).font(.callout).textSelection(.enabled)
                    .padding(8)
                    .background(bubbleColor, in: RoundedRectangle(cornerRadius: 10))
            }
            if !m.isFromMe { Spacer(minLength: 24) }
        }
    }
}

// MARK: - Editar y agendar

struct EventEditView: View {
    let row: EventRow
    let onConfirm: (String, Date, Date?, String?) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var start: Date
    @State private var hasEnd: Bool
    @State private var end: Date
    @State private var location: String

    init(row: EventRow, onConfirm: @escaping (String, Date, Date?, String?) -> Void) {
        self.row = row
        self.onConfirm = onConfirm
        let s = CalendarService.date(fromISO: row.startISO) ?? Date()
        let e = CalendarService.date(fromISO: row.endISO)
        _title = State(initialValue: row.scheduleTitle)   // arranca con el preview enriquecido
        _start = State(initialValue: s)
        _hasEnd = State(initialValue: e != nil)
        _end = State(initialValue: e ?? s.addingTimeInterval(3600))
        _location = State(initialValue: row.location ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(Loc.t("Edit and add", "Editar y agendar")).font(.headline).padding()
            Form {
                TextField(Loc.t("Title", "Título"), text: $title)
                if row.scheduleTitle != row.title {
                    Text(Loc.t("Title inferred by the LLM: \(row.title)", "Título inferido por el LLM: \(row.title)"))
                        .font(.caption2).foregroundStyle(.tertiary)
                }
                DatePicker(Loc.t("Start", "Inicio"), selection: $start)
                Toggle(Loc.t("Set end time", "Definir hora de fin"), isOn: $hasEnd)
                if hasEnd { DatePicker(Loc.t("End", "Fin"), selection: $end) }
                TextField(Loc.t("Location", "Lugar"), text: $location)
                if !row.evidence.isEmpty {
                    Section(Loc.t("Original message", "Mensaje original")) {
                        Text(row.evidence).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Button(Loc.t("Cancel", "Cancelar")) { dismiss() }
                Spacer()
                Button(Loc.t("Add to calendar", "Agregar al calendario")) {
                    onConfirm(title, start, hasEnd ? end : nil,
                              location.isEmpty ? nil : location)
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 480, height: 580)
    }
}

// MARK: - Helpers de UI

@MainActor @ViewBuilder private func banner(_ text: String, color: Color) -> some View {
    HStack {
        Image(systemName: color == .red ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
        Text(text).font(.caption); Spacer()
    }
    .foregroundStyle(color)
    .padding(8)
    .background(color.opacity(0.1))
    .padding(.horizontal)
}

private struct EmptyEventsView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "calendar.badge.exclamationmark")
                .font(.largeTitle).foregroundStyle(.secondary)
            Text(Loc.t("No upcoming events", "No hay eventos próximos")).font(.headline)
            Text(Loc.t("Turn on 'Past' to see history, or run ws2book extract.",
                       "Activá 'Pasados' para ver el historial, o corré ws2book extract."))
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding()
    }
}
