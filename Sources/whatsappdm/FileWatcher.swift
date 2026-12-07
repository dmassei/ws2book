import Foundation
import CoreServices

/// Observa una carpeta con FSEvents y dispara un callback (debounced) ante cambios.
/// Se usa sobre la carpeta del ChatStorage para reaccionar a escrituras del -wal.
/// Estado mutable tocado solo en su cola serial; marcado @unchecked Sendable.
final class FileWatcher: @unchecked Sendable {
    private var stream: FSEventStreamRef?
    private let paths: [String]
    private let latency: CFTimeInterval
    private let queue = DispatchQueue(label: "whatsappdm.fswatcher")
    private let onChange: () -> Void

    // Debounce: coalesce ráfagas de eventos en una sola corrida.
    private var pending: DispatchWorkItem?
    private let debounce: TimeInterval

    init(paths: [String], latency: CFTimeInterval = 1.0, debounce: TimeInterval = 1.0,
         onChange: @escaping () -> Void) {
        self.paths = paths
        self.latency = latency
        self.debounce = debounce
        self.onChange = onChange
    }

    func start() {
        let info = Unmanaged.passUnretained(self).toOpaque()
        var context = FSEventStreamContext(version: 0, info: info,
                                           retain: nil, release: nil, copyDescription: nil)
        // Callback en C: recupera self por el puntero info y coalesce.
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<FileWatcher>.fromOpaque(info).takeUnretainedValue().schedule()
        }
        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault, callback, &context, paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        ) else { return }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    /// Reprograma el callback tras `debounce` segundos, cancelando el pendiente.
    private func schedule() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange() }
        pending = work
        queue.asyncAfter(deadline: .now() + debounce, execute: work)
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }
}
