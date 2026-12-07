import Foundation
import Vision
import CoreImage
import AppKit

/// OCR local on-demand con Vision de macOS. Sin API ni costo externo.
enum OCR {
    /// Resuelve la ruta absoluta de un adjunto a partir de ZMEDIALOCALPATH.
    static func resolve(mediaLocalPath: String) -> URL? {
        if mediaLocalPath.hasPrefix("/") { return URL(fileURLWithPath: mediaLocalPath) }
        return Paths.mediaRoot.appendingPathComponent(mediaLocalPath)
    }

    /// Extrae texto de una imagen (flyer). Devuelve nil si no hay imagen o no se leyó nada.
    static func text(fromImageAt path: String) -> String? {
        guard let url = resolve(mediaLocalPath: path),
              FileManager.default.fileExists(atPath: url.path),
              let image = NSImage(contentsOf: url),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["es-AR", "es", "en"]

        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        do { try handler.perform([request]) } catch { return nil }

        let lines = (request.results ?? []).compactMap {
            $0.topCandidates(1).first?.string
        }
        let joined = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }
}
