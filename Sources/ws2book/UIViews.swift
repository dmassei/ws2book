import SwiftUI

/// Vista única de 3 paneles: whitelist (izq) · eventos (centro) · flyer/detalle (der).
struct ContentView: View {
    @StateObject private var eventsVM = EventsVM()
    @State private var selectedID: Int64?
    @State private var editingRow: EventRow?

    private var selectedRow: EventRow? { eventsVM.rows.first { $0.id == selectedID } }

    var body: some View {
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
        .frame(minWidth: 1060, minHeight: 600)
        .sheet(item: $editingRow) { row in
            EventEditView(row: row) { title, start, end, location in
                eventsVM.addToCalendarEdited(id: row.id, title: title, start: start, end: end, location: location)
                editingRow = nil
            }
        }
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
                    Text("Lista blanca").font(.title3.bold())
                    Text("\(selected.count) seleccionados").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { showingPicker = true } label: { Label("Editar", systemImage: "slider.horizontal.3") }
                    .controlSize(.small)
            }
            .padding(.horizontal).padding(.top)

            if let error = vm.error { banner(error, color: .red) }

            if selected.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.largeTitle).foregroundStyle(.secondary)
                    Text("Sin chats en la lista").font(.callout).foregroundStyle(.secondary)
                    Text("Tocá Editar para elegir").font(.caption).foregroundStyle(.tertiary)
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
                        .buttonStyle(.borderless).help("Quitar de la lista")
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
                Text("Elegir chats").font(.headline)
                Spacer()
                Text("\(vm.rows.filter { $0.selected }.count) seleccionados")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()

            TextField("Filtrar…", text: $filter)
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
                Button("Listo") { vm.save(); dismiss() }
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
                    Text("Eventos").font(.title3.bold())
                    Text("\(vm.rows.count) \(vm.showPast ? "(incluye últimos 7 días)" : "próximos")")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Ocultar agendados", isOn: Binding(
                    get: { vm.hideScheduled }, set: { vm.setHideScheduled($0) }))
                    .toggleStyle(.switch).font(.caption)
                    .help("Ocultar los eventos que ya agregaste al Calendario")
                Toggle("Pasados", isOn: Binding(
                    get: { vm.showPast }, set: { vm.setShowPast($0) }))
                    .toggleStyle(.switch).font(.caption)
                    .help("Mostrar también eventos recientes del pasado")
                if vm.busy {
                    ProgressView().controlSize(.small)
                    if let st = vm.status { Text(st).font(.caption).foregroundStyle(.secondary) }
                } else {
                    Button { vm.refresh() } label: { Image(systemName: "arrow.clockwise") }
                        .controlSize(.small).help("Buscar eventos nuevos y actualizar")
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
                    .help("El mismo evento llegó por varios chats; se muestra una sola vez")
            }

            HStack(spacing: 10) {
                Spacer()
                Button { onDismiss() } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless).controlSize(.small)
                    .help("Descartar: no volver a mostrarlo")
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
            Label("En calendario", systemImage: "checkmark.seal.fill")
                .font(.caption).foregroundStyle(.green)
        } else {
            HStack(spacing: 6) {
                Button(action: onAdd) { Label("Agendar", systemImage: "calendar.badge.plus") }
                    .controlSize(.small)
                Button(action: onEdit) { Image(systemName: "square.and.pencil") }
                    .controlSize(.small).help("Editar y agendar")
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
                                Text("LLM infirió: \(row.title)")
                                    .font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                        Spacer()
                        Button { onDismiss() } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).help("Descartar: no volver a mostrarlo")
                        CalendarStatus(added: row.addedToCalendar, onAdd: onCalendar, onEdit: onEdit)
                    }
                    detailLine("clock", row.whenText)
                    if let loc = row.location, !loc.isEmpty { detailLine("mappin.and.ellipse", loc) }
                    detailLine(row.isFromImage ? "photo.on.rectangle" : "text.bubble", row.originText)
                    if !row.evidence.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.isFromImage ? "Texto del flyer (OCR)" : "Mensaje")
                                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Text(row.evidence).font(.callout).textSelection(.enabled)
                        }
                    }

                    Divider()
                    Text("Contexto de la conversación")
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
                Text("Tocá un evento").foregroundStyle(.secondary)
                Text("Acá se ve el flyer y el detalle completo")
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
                Text("Flyer no disponible en esta copia de prueba")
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
                Text("No se pudo leer el contexto (¿Full Disk Access?): \(e)")
                    .font(.caption).foregroundStyle(.secondary)
            } else if vm.messages.isEmpty {
                Text("Sin contexto disponible").font(.caption).foregroundStyle(.tertiary)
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
                Text("Resumiendo con IA…").font(.caption).foregroundStyle(.secondary)
            }
        } else if let s = vm.summary {
            VStack(alignment: .leading, spacing: 4) {
                Label("Resumen IA", systemImage: "sparkles")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(s).font(.callout).textSelection(.enabled)
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        } else {
            Button { vm.summarize(anchor: anchor) } label: {
                Label("Resumir con IA", systemImage: "sparkles")
            }
            .controlSize(.small).disabled(vm.messages.isEmpty)
        }
        if let e = vm.summaryError {
            Text("Resumen: \(e)").font(.caption).foregroundStyle(.secondary)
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
                        Text("evento").font(.caption2.bold())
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
            Text("Editar y agendar").font(.headline).padding()
            Form {
                TextField("Título", text: $title)
                if row.scheduleTitle != row.title {
                    Text("Título inferido por el LLM: \(row.title)")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
                DatePicker("Inicio", selection: $start)
                Toggle("Definir hora de fin", isOn: $hasEnd)
                if hasEnd { DatePicker("Fin", selection: $end) }
                TextField("Lugar", text: $location)
                if !row.evidence.isEmpty {
                    Section("Mensaje original") {
                        Text(row.evidence).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Button("Cancelar") { dismiss() }
                Spacer()
                Button("Agregar al calendario") {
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
            Text("No hay eventos próximos").font(.headline)
            Text("Activá 'Pasados' para ver el historial, o corré ws2book extract.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding()
    }
}
