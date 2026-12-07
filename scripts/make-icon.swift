// Dibuja el ícono de ws2book (calendario + burbuja de chat), sin logos de marca.
// Uso: swift scripts/make-icon.swift resources/icon-1024.png
import AppKit

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let S: CGFloat = 1024

let img = NSImage(size: NSSize(width: S, height: S))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
    NSColor(srgbRed: r/255, green: g/255, blue: b/255, alpha: 1)
}

// --- Calendario (forma principal, rounded square casi full-bleed) ---
let pad: CGFloat = 70
let card = NSRect(x: pad, y: pad + 20, width: S - 2*pad, height: S - 2*pad - 10)
let radius: CGFloat = 170
let cardPath = NSBezierPath(roundedRect: card, xRadius: radius, yRadius: radius)

// sombra suave
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36,
              color: NSColor.black.withAlphaComponent(0.22).cgColor)
color(255, 255, 255).setFill()
cardPath.fill()
ctx.restoreGState()

// cuerpo blanco
color(252, 252, 252).setFill()
cardPath.fill()

// banda superior (header) con color distintivo — índigo/violeta
cardPath.setClip()
let headerH = card.height * 0.30
let header = NSRect(x: card.minX, y: card.maxY - headerH, width: card.width, height: headerH)
let grad = NSGradient(starting: color(124, 92, 255), ending: color(99, 102, 241))!
grad.draw(in: header, angle: -90)

// anillos del calendario (dos "binder holes")
color(236, 236, 240).setFill()
for dx in [CGFloat(0.34), 0.66] {
    let x = card.minX + card.width * dx
    let ring = NSBezierPath(ovalIn: NSRect(x: x - 26, y: card.maxY - headerH - 26, width: 52, height: 90))
    ring.fill()
}

// número del día (fecha distinta a la original)
let dayStyle = NSMutableParagraphStyle(); dayStyle.alignment = .center
let dayAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 430, weight: .bold),
    .foregroundColor: color(40, 42, 54),
    .paragraphStyle: dayStyle,
]
let day = "9" as NSString
let daySize = day.size(withAttributes: dayAttrs)
let bodyMid = (card.minY + (card.maxY - headerH)) / 2
day.draw(in: NSRect(x: card.minX, y: bodyMid - daySize.height/2 - 20,
                    width: card.width, height: daySize.height), withAttributes: dayAttrs)

// resetear clip
NSGraphicsContext.current!.cgContext.resetClip()

// --- Badge de chat (esquina inferior izquierda), fondo verde ---
let bSize: CGFloat = 360
let badge = NSRect(x: 40, y: 20, width: bSize, height: bSize)
let badgePath = NSBezierPath(roundedRect: badge, xRadius: 95, yRadius: 95)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 22,
              color: NSColor.black.withAlphaComponent(0.25).cgColor)
color(31, 190, 91).setFill()   // verde "mensajería", distinto del logo de marca
badgePath.fill()
ctx.restoreGState()

// burbuja de chat genérica (blanca) con cola, + 3 puntos
let bub = NSRect(x: badge.minX + 78, y: badge.minY + 110, width: bSize - 156, height: bSize - 200)
let bubPath = NSBezierPath(roundedRect: bub, xRadius: 55, yRadius: 55)
// cola
let tail = NSBezierPath()
tail.move(to: NSPoint(x: bub.minX + 55, y: bub.minY + 8))
tail.line(to: NSPoint(x: bub.minX + 10, y: bub.minY - 55))
tail.line(to: NSPoint(x: bub.minX + 115, y: bub.minY + 10))
tail.close()
color(255, 255, 255).setFill()
bubPath.fill()
tail.fill()
// 3 puntos
color(31, 190, 91).setFill()
let dotY = bub.midY - 20
for dx in [CGFloat(-70), 0, 70] {
    NSBezierPath(ovalIn: NSRect(x: bub.midX + dx - 22, y: dotY, width: 44, height: 44)).fill()
}

img.unlockFocus()

// --- Guardar PNG ---
guard let tiff = img.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("no se pudo generar PNG\n".utf8)); exit(1)
}
try! png.write(to: URL(fileURLWithPath: outPath))
print("✓ ícono: \(outPath)")
