import Cocoa
import ServiceManagement

/// WakeyWake — a tiny menu-bar app that keeps your Mac awake by driving the
/// built-in `caffeinate` command.
///
/// - Left-click the menu-bar icon: toggle "keep awake" on/off.
/// - Right-click (or control-click): a menu with timed sessions, options, quit.
///
/// The `caffeinate` child process is launched with `-w <our pid>` so the macOS
/// power assertion is automatically released if WakeyWake ever dies unexpectedly
/// (crash, force-quit). It is also explicitly terminated on toggle-off and on
/// normal quit.
@main
final class AppDelegate: NSObject, NSApplicationDelegate {

    // MARK: - State

    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var caffeinateProcess: Process?
    private var autoOffTimer: Timer?
    private var sessionEndDate: Date?

    private let defaults = UserDefaults.standard
    private static let keepDisplayKey = "keepDisplayAwake"

    /// Whether to also prevent the display from sleeping (`caffeinate -d`).
    /// Defaults to `true` — most people expect the screen to stay on too.
    private var keepDisplayAwake: Bool {
        get { defaults.object(forKey: Self.keepDisplayKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.keepDisplayKey) }
    }

    /// True while a `caffeinate` process is currently running.
    private var isActive: Bool { caffeinateProcess?.isRunning == true }

    // MARK: - Entry point

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()  // blocks; keeps `delegate` retained on this stack frame
    }

    // MARK: - App lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu-bar-only app: no Dock icon, no app menu bar.
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        updateUI()
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopCaffeinate()
    }

    // MARK: - Status item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // Attach the menu so a click (left or right) drops it down, like every
        // other menu-bar item. The menu's contents are rebuilt on each open via
        // NSMenuDelegate so they always reflect the current state.
        menu.delegate = self
        statusItem.menu = menu
    }

    // MARK: - Toggle / start / stop

    @objc private func toggle() {
        if isActive {
            stopCaffeinate()
        } else {
            startCaffeinate(duration: nil)
        }
        updateUI()
    }

    /// Start `caffeinate`. `duration == nil` means stay awake until turned off.
    private func startCaffeinate(duration: TimeInterval?) {
        stopCaffeinate()  // guarantee a single caffeinate instance

        // `-i` prevents idle system sleep; `-d` also keeps the display on.
        // `-w <pid>` ties the assertion to our lifetime as a crash-safety net.
        var args: [String] = []
        if keepDisplayAwake { args.append("-d") }
        args.append("-i")
        args.append(contentsOf: ["-w", "\(ProcessInfo.processInfo.processIdentifier)"])

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        process.arguments = args
        process.standardOutput = nil
        process.standardError = nil
        process.terminationHandler = { [weak self, weak process] _ in
            // Fires on a background thread when caffeinate exits on its own
            // (e.g. killed externally). Reflect that in the UI — but only if
            // this is *still* the current process. A handler for an
            // already-replaced process must not clobber its successor, or we'd
            // orphan a live caffeinate while the UI claims to be inactive.
            DispatchQueue.main.async {
                guard let self, let process, self.caffeinateProcess === process else { return }
                self.caffeinateProcess = nil
                self.cancelAutoOffTimer()
                self.sessionEndDate = nil
                self.updateUI()
            }
        }

        do {
            try process.run()
            caffeinateProcess = process
        } catch {
            caffeinateProcess = nil
            presentError("Couldn't start caffeinate.\n\n\(error.localizedDescription)")
            return
        }

        if let duration {
            sessionEndDate = Date().addingTimeInterval(duration)
            // Add in .common mode so it still fires while a menu is being
            // tracked (the default mode is suspended during menu tracking).
            let timer = Timer(timeInterval: duration, repeats: false) { [weak self] _ in
                self?.stopCaffeinate()
                self?.updateUI()
            }
            RunLoop.main.add(timer, forMode: .common)
            autoOffTimer = timer
        } else {
            sessionEndDate = nil
        }
    }

    private func stopCaffeinate() {
        cancelAutoOffTimer()
        sessionEndDate = nil
        guard let process = caffeinateProcess else { return }
        caffeinateProcess = nil
        // Detach the handler so our deliberate termination doesn't re-enter UI.
        process.terminationHandler = nil
        if process.isRunning {
            process.terminate()
        }
    }

    private func cancelAutoOffTimer() {
        autoOffTimer?.invalidate()
        autoOffTimer = nil
    }

    // MARK: - Menu

    /// Rebuild the dropdown's contents to match the current state. Called by the
    /// menu delegate every time the user clicks the menu-bar icon.
    private func rebuildMenu() {
        menu.removeAllItems()

        let header = NSMenuItem(title: statusDescription(), action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let toggleItem = NSMenuItem(
            title: isActive ? "Turn Off" : "Keep Awake",
            action: #selector(toggle), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let timedItem = NSMenuItem(title: "Keep Awake For…", action: nil, keyEquivalent: "")
        let timedMenu = NSMenu()
        let durations: [(String, TimeInterval)] = [
            ("15 Minutes", 15 * 60),
            ("30 Minutes", 30 * 60),
            ("1 Hour", 60 * 60),
            ("2 Hours", 2 * 60 * 60),
            ("5 Hours", 5 * 60 * 60),
        ]
        for (title, seconds) in durations {
            let item = NSMenuItem(title: title, action: #selector(startTimed(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = seconds
            timedMenu.addItem(item)
        }
        timedItem.submenu = timedMenu
        menu.addItem(timedItem)

        menu.addItem(.separator())

        let displayItem = NSMenuItem(
            title: "Keep Display Awake",
            action: #selector(toggleKeepDisplayAwake), keyEquivalent: "")
        displayItem.target = self
        displayItem.state = keepDisplayAwake ? .on : .off
        menu.addItem(displayItem)

        let loginItem = NSMenuItem(
            title: "Launch at Login",
            action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        // .requiresApproval means "registered, pending the user's OK" — that's
        // still the user's intent of "on".
        let loginStatus = SMAppService.mainApp.status
        loginItem.state = (loginStatus == .enabled || loginStatus == .requiresApproval) ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())

        let aboutItem = NSMenuItem(title: "About WakeyWake", action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        let quitItem = NSMenuItem(title: "Quit WakeyWake", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func statusDescription() -> String {
        guard isActive else { return "Sleep allowed" }
        guard let end = sessionEndDate else { return "Awake — until turned off" }
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return "Awake — until \(formatter.string(from: end))"
    }

    // MARK: - Menu actions

    @objc private func startTimed(_ sender: NSMenuItem) {
        guard let seconds = sender.representedObject as? TimeInterval else { return }
        startCaffeinate(duration: seconds)
        updateUI()
    }

    @objc private func toggleKeepDisplayAwake() {
        keepDisplayAwake.toggle()
        // Apply immediately if we're currently keeping the Mac awake.
        if isActive {
            let remaining = sessionEndDate?.timeIntervalSinceNow
            let nextDuration = (remaining.map { $0 > 0 } == true) ? remaining : nil
            startCaffeinate(duration: nextDuration)
        }
        updateUI()
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled, .requiresApproval:
                try service.unregister()
            default:
                try service.register()
                // Registration often lands in .requiresApproval rather than
                // .enabled; tell the user where to finish the job.
                if service.status == .requiresApproval {
                    presentLoginApprovalNotice()
                }
            }
        } catch {
            presentError("""
                Couldn't change the Launch at Login setting.

                \(error.localizedDescription)

                You can manage it in System Settings › General › Login Items.
                """)
        }
    }

    private func presentLoginApprovalNotice() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Approve WakeyWake in Login Items"
        alert.informativeText = "WakeyWake will launch at login once you enable it under "
            + "System Settings › General › Login Items."
        alert.addButton(withTitle: "Open Login Items")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "WakeyWake"
        alert.informativeText = """
            A tiny menu-bar app that keeps your Mac awake using the built-in \
            caffeinate command.

            Click the icon for a menu where you can toggle keep-awake, start a \
            timed session, and change options.
            """
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - UI

    private func updateUI() {
        guard let button = statusItem?.button else { return }
        let active = isActive
        let symbolName = active ? "cup.and.saucer.fill" : "cup.and.saucer"
        let description = active ? "WakeyWake active" : "WakeyWake inactive"
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: description)
        image?.isTemplate = true
        button.image = image
        button.toolTip = active
            ? "WakeyWake — keeping your Mac awake"
            : "WakeyWake — your Mac can sleep"
    }

    private func presentError(_ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "WakeyWake"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

// MARK: - NSMenuDelegate

extension AppDelegate: NSMenuDelegate {
    /// Refresh the dropdown's contents (status line, toggle label, checkmarks)
    /// just before it's shown, so it always reflects the live state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }
}
