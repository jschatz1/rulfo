import AppKit
import SwiftUI

/// Menu bar app lifecycle management
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var server: GrammarRewriteServer?
    private var engine: LLMEngine?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide dock icon - we're a menu bar app
        NSApp.setActivationPolicy(.accessory)

        setupMenuBar()
        Task {
            await loadModelAndStartServer()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        server?.stop()
    }

    // MARK: - Menu Bar Setup

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "text.quote", accessibilityDescription: "Rulfo")
            button.action = #selector(togglePopover)
            button.target = self
        }

        setupMenu()
    }

    private func setupMenu() {
        let menu = NSMenu()

        // Status header
        let statusItem = NSMenuItem(title: "Rulfo Grammar Server", action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        menu.addItem(statusItem)

        menu.addItem(NSMenuItem.separator())

        // Server status (updated dynamically)
        let serverStatusItem = NSMenuItem(title: "Server: Starting...", action: nil, keyEquivalent: "")
        serverStatusItem.tag = 100
        menu.addItem(serverStatusItem)

        let modelStatusItem = NSMenuItem(title: "Model: Loading...", action: nil, keyEquivalent: "")
        modelStatusItem.tag = 101
        menu.addItem(modelStatusItem)

        menu.addItem(NSMenuItem.separator())

        // Actions
        menu.addItem(NSMenuItem(title: "Open Test Window", action: #selector(openTestWindow), keyEquivalent: "t"))
        menu.addItem(NSMenuItem(title: "Copy Server URL", action: #selector(copyServerURL), keyEquivalent: "c"))

        menu.addItem(NSMenuItem.separator())

        menu.addItem(NSMenuItem(title: "Quit Rulfo", action: #selector(quitApp), keyEquivalent: "q"))

        self.statusItem?.menu = menu

        // Observe status changes
        Task { @MainActor in
            for await _ in ServerStatus.shared.$serverState.values {
                updateMenuStatus()
            }
        }
        Task { @MainActor in
            for await _ in ServerStatus.shared.$modelState.values {
                updateMenuStatus()
            }
        }
    }

    @MainActor
    private func updateMenuStatus() {
        guard let menu = statusItem?.menu else { return }

        if let serverItem = menu.item(withTag: 100) {
            serverItem.title = "Server: \(ServerStatus.shared.serverState.statusText)"
        }
        if let modelItem = menu.item(withTag: 101) {
            modelItem.title = "Model: \(ServerStatus.shared.modelState.statusText)"
        }

        // Update icon based on state
        if let button = statusItem?.button {
            let imageName: String
            if ServerStatus.shared.serverState.isRunning && ServerStatus.shared.modelState.isReady {
                imageName = "text.quote"  // Normal
            } else if case .error = ServerStatus.shared.serverState {
                imageName = "exclamationmark.triangle"  // Error
            } else if case .error = ServerStatus.shared.modelState {
                imageName = "exclamationmark.triangle"  // Error
            } else {
                imageName = "ellipsis.circle"  // Loading
            }
            button.image = NSImage(systemSymbolName: imageName, accessibilityDescription: "Rulfo")
        }
    }

    // MARK: - Server & Model

    private func loadModelAndStartServer() async {
        // Load model
        await MainActor.run {
            ServerStatus.shared.modelState = .loading
        }

        do {
            let modelURL = ModelLocator.modelURL()
            let config = LLMEngine.Config(modelPath: modelURL.path)
            engine = try LLMEngine(config: config)

            await MainActor.run {
                ServerStatus.shared.modelState = .loaded
            }
        } catch {
            await MainActor.run {
                ServerStatus.shared.modelState = .error(error.localizedDescription)
            }
            return
        }

        // Start server
        await MainActor.run {
            ServerStatus.shared.serverState = .starting
        }

        do {
            server = try GrammarRewriteServer(engine: engine!, port: 7842)
            try server?.start()

            await MainActor.run {
                ServerStatus.shared.serverState = .running(port: 7842)
            }
        } catch {
            await MainActor.run {
                ServerStatus.shared.serverState = .error(error.localizedDescription)
            }
        }
    }

    // MARK: - Actions

    @objc private func togglePopover() {
        // For now, just show menu. Could show a popover with more details.
    }

    @objc private func openTestWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 500),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Rulfo Test"
        window.contentView = NSHostingView(rootView: ContentView())
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func copyServerURL() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("http://127.0.0.1:7842", forType: .string)
    }

    @objc private func quitApp() {
        server?.stop()
        NSApp.terminate(nil)
    }
}
