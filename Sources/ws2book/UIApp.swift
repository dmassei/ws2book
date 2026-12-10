import AppKit
import SwiftUI

/// Levanta la UI (sin @main para no chocar con el top-level de main.swift).
@MainActor
func launchUI() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    static let repoURL = "https://github.com/dmassei/ws2book"

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = buildMainMenu()

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        window.title = "ws2book"
        window.setFrameAutosaveName("MainWindow")
        window.center()
        window.contentView = NSHostingView(rootView: ContentView())
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    @objc func openRepo() {
        if let u = URL(string: AppDelegate.repoURL) { NSWorkspace.shared.open(u) }
    }

    // MARK: - Barra de menú

    /// Menú nativo mínimo pero completo: Salir (⌘Q), edición (copiar/pegar), ventana y ayuda.
    /// Sin esto la app no tiene forma visible de cerrarse ni atajos estándar.
    private func buildMainMenu() -> NSMenu {
        let main = NSMenu()

        // Menú de la app (el título se muestra en negrita como nombre de la app).
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu(title: "ws2book")
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: Loc.t("About ws2book", "Acerca de ws2book"),
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: Loc.t("Hide ws2book", "Ocultar ws2book"),
                        action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(title: Loc.t("Hide Others", "Ocultar otros"),
                                    action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(withTitle: Loc.t("Show All", "Mostrar todo"),
                        action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: Loc.t("Quit ws2book", "Salir de ws2book"),
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        // Edición: para que copiar/pegar funcionen en los campos de texto.
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let editMenu = NSMenu(title: Loc.t("Edit", "Edición"))
        editItem.submenu = editMenu
        editMenu.addItem(withTitle: Loc.t("Undo", "Deshacer"), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: Loc.t("Redo", "Rehacer"), action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: Loc.t("Cut", "Cortar"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: Loc.t("Copy", "Copiar"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: Loc.t("Paste", "Pegar"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: Loc.t("Select All", "Seleccionar todo"),
                         action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        // Ventana.
        let winItem = NSMenuItem()
        main.addItem(winItem)
        let winMenu = NSMenu(title: Loc.t("Window", "Ventana"))
        winItem.submenu = winMenu
        winMenu.addItem(withTitle: Loc.t("Minimize", "Minimizar"),
                        action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winMenu.addItem(withTitle: Loc.t("Zoom", "Zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = winMenu

        // Ayuda → repositorio.
        let helpItem = NSMenuItem()
        main.addItem(helpItem)
        let helpMenu = NSMenu(title: Loc.t("Help", "Ayuda"))
        helpItem.submenu = helpMenu
        helpMenu.addItem(withTitle: Loc.t("ws2book on GitHub", "ws2book en GitHub"),
                         action: #selector(AppDelegate.openRepo), keyEquivalent: "")
        NSApp.helpMenu = helpMenu

        return main
    }
}
