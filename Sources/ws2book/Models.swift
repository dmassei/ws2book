import Foundation

/// Tipos de mensaje verificados contra datos reales (2026-12-07).
enum MessageType: Int64 {
    case text = 0
    case image = 1       // .jpg -> objetivo del OCR
    case video = 2       // .mp4/.mov
    case audio = 3       // .opus -> se ignora
    case document = 8    // .pdf/.docx/...
    case sticker = 15    // .webp
    // El resto se trata como `other`.
}

/// Un chat/sesión del origen.
struct Chat {
    let pk: Int64
    let partnerName: String
    let contactJID: String
    let isGroup: Bool        // ZSESSIONTYPE == 1
    let messageCount: Int64
    let lastMessageDate: Date?
}

/// Un mensaje de contexto (vecino del evento) leído del origen, para el panel.
struct ContextMessage: Identifiable {
    let id: Int64        // Z_PK
    let timeDisplay: String
    let isFromMe: Bool
    let sender: String
    let text: String
    let isAnchor: Bool   // es el mensaje del evento
}

/// Un mensaje crudo leído del origen (antes de decidir importancia).
struct SourceMessage {
    let pk: Int64
    let stanzaID: String
    let date: Date
    let isFromMe: Bool
    let type: Int64
    let text: String?
    let pushName: String?
    let chatPK: Int64
    let chatName: String
    let isGroup: Bool
    let mediaLocalPath: String?   // relativa a Paths.mediaRoot, para imágenes
}
