import Cocoa
import Security
import ServiceManagement

final class GuardWindow: NSObject, NSApplicationDelegate {
    let window = NSWindow(contentRect: NSMakeRect(0,0,460,398), styleMask: [.titled,.closable,.miniaturizable], backing: .buffered, defer: false)
    let toggle = NSSwitch()
    let browserSwitch = NSSwitch()
    let browserNote = NSTextField(labelWithString: "")
    var stoppingBrowsers = false
    let status = NSTextField(labelWithString: "")
    let detail = NSTextField(wrappingLabelWithString: "")
    let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Extension Guard")
    var config: URL { folder.appendingPathComponent("extension-ids.json") }
    var profile: URL { folder.appendingPathComponent("ExtensionGuard.mobileconfig") }
    var pending = false
    private let login = NSButton(checkboxWithTitle: "Start in background at login", target: nil, action: nil)

    private let quitLock = NSButton(checkboxWithTitle: "Require password to quit while blocking browsers", target: nil, action: nil)
    private var requiresQuitPassword: Bool {
        (UserDefaults.standard.object(forKey: "requireQuitPasswordOutsideExamplify") as? Bool) ?? true
    }

    private func examplifyRunning() -> Bool {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "ES.Examplify")
        guard !apps.isEmpty else { return false }
        let rule = #"identifier "ES.Examplify" and anchor apple generic and certificate leaf[subject.OU] = "5P9D4ESR3W""#
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
              let requirement = requirement else { return false }
        return apps.contains { app in
            var code: SecCode?
            let attrs = [kSecGuestAttributePid as String: app.processIdentifier]
            guard SecCodeCopyGuestWithAttributes(nil, attrs as CFDictionary, [], &code) == errSecSuccess,
                  let code = code else { return false }
            return SecCodeCheckValidity(code, [], requirement) == errSecSuccess && !app.isTerminated
        }
    }

    @objc private func syncQuitLock() {
        let paused = examplifyRunning()
        quitLock.title = paused ? "Quit password paused · Examplify is running" : "Require password to quit outside Examplify"
        quitLock.isEnabled = !paused
        quitLock.state = requiresQuitPassword && !paused ? .on : .off
    }

    @objc private func changeQuitLock() {
        let enable = quitLock.state == .on
        syncQuitLock()
        guard quitLock.isEnabled, authorize(enable ? "Require a password to quit" : "Allow quitting without a password") else { return }
        UserDefaults.standard.set(enable, forKey: "requireQuitPasswordOutsideExamplify")
        syncQuitLock()
    }

    private func syncLogin() {
        guard #available(macOS 13, *) else { login.isHidden = true; return }
        let state = SMAppService.mainApp.status
        login.state = state == .enabled ? .on : .off
        login.title = state == .requiresApproval ? "Allow login in System Settings…" : "Start in background at login"
    }

    @objc private func changeLogin() {
        guard #available(macOS 13, *) else { return }
        let enable = login.state == .on
        syncLogin()
        guard authorize("Change login settings") else { return }
        defer { syncLogin() }
        let service = SMAppService.mainApp
        do {
            if enable {
                if service.status != .requiresApproval { try service.register() }
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            } else {
                try service.unregister()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private var statusItem: NSStatusItem?

    @objc private func openControls() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        syncLogin()
        refresh()
    }

    @objc private func quitFromMenu() {
        // Finish menu tracking before presenting the modal password prompt.
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.terminate(nil)
        }
    }

    private func installMenuBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        if let image = NSImage(systemSymbolName: "shield", accessibilityDescription: "Extension Guard") {
            image.isTemplate = true
            item.button?.image = image
        } else {
            item.button?.title = "Guard"
        }
        item.button?.toolTip = "Extension Guard"
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Extension Guard", action: #selector(openControls), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Extension Guard…", action: #selector(quitFromMenu), keyEquivalent: "q").target = self
        item.menu = menu
        // Accessory apps do not own the system menu bar. Handle only our own window.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.window === self?.window,
               event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
               event.charactersIgnoringModifiers == "q" {
                NSApp.terminate(nil)
                return nil
            }
            return event
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenuBarItem()
        window.title = "Extension Guard"
        let view = window.contentView!
        let title = NSTextField(labelWithString: "Extension protection")
        title.font = .systemFont(ofSize: 23, weight: .bold)
        title.frame = NSMakeRect(26,330,340,36)
        toggle.frame = NSMakeRect(380,337,52,26)
        toggle.target = self
        toggle.action = #selector(change)
        toggle.setAccessibilityLabel("Extension protection")
        status.frame = NSMakeRect(26,289,410,26)
        status.font = .systemFont(ofSize: 16, weight: .semibold)
        detail.frame = NSMakeRect(26,199,404,84)
        detail.textColor = .secondaryLabelColor
        detail.font = .systemFont(ofSize: 14)
        let edit = NSButton(title: "Configuration…", target: self, action: #selector(reveal))
        edit.frame = NSMakeRect(18,18,160,34)
        let check = NSButton(title: "Refresh", target: self, action: #selector(verify))
        check.frame = NSMakeRect(326,18,114,34)
        let stop = NSTextField(labelWithString: "Stop other browsers")
        stop.font = .systemFont(ofSize: 16, weight: .semibold)
        stop.frame = NSMakeRect(26,171,320,23)
        browserSwitch.frame = NSMakeRect(380,166,52,26)
        browserSwitch.setAccessibilityLabel("Stop other browsers")
        browserSwitch.target = self
        browserSwitch.action = #selector(changeBrowserMode)
        browserNote.frame = NSMakeRect(26,146,410,20)
        browserNote.font = .systemFont(ofSize: 12)
        browserNote.textColor = .secondaryLabelColor
        let password = NSButton(title: "Password…", target: self, action: #selector(passwordSettings))
        password.frame = NSMakeRect(174,18,146,34)
        let divider = NSBox(frame: NSMakeRect(26,64,408,1))
        divider.boxType = .separator
        [title,toggle,status,detail,edit,check,stop,password,browserSwitch,browserNote,divider].forEach { view.addSubview($0) }
        login.target = self
        login.action = #selector(changeLogin)
        login.frame = NSMakeRect(24,111,408,24)
        view.addSubview(login)
        quitLock.frame = NSMakeRect(24,77,420,24)
        quitLock.target = self
        quitLock.action = #selector(changeQuitLock)
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier == "ES.Examplify" else { return }
                self?.syncQuitLock()
            }
        }
        syncQuitLock()
        view.addSubview(quitLock)
        syncLogin()
        configureBrowserMode()
        window.center()
        let event = NSAppleEventManager.shared().currentAppleEvent
        let loginLaunch = event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
            || event?.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) != nil
        if !loginLaunch {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            refresh()
        } else if !stoppingBrowsers {
            NSApp.terminate(nil)
            return
        }
        let timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            if self?.window.isVisible == true { self?.refresh() }
        }
        timer.tolerance = 1
    }
    private var confirmingQuit = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard requiresQuitPassword, !examplifyRunning() else { return .terminateNow }
        // Allow system session transitions without holding up logout.
        if let event = NSAppleEventManager.shared().currentAppleEvent,
           event.eventID == AEEventID(kAEQuitApplication),
           let why = event.paramDescriptor(forKeyword: AEKeyword(kAEQuitReason))?.enumCodeValue,
           [kAEShutDown, kAERestart, kAEReallyLogOut, kAELogOut, kAEQuitAll].contains(why) {
            return .terminateNow
        }
        guard !confirmingQuit, sender.modalWindow == nil else { return .terminateCancel }
        confirmingQuit = true
        defer { confirmingQuit = false }
        sender.activate(ignoringOtherApps: true)
        return authorize("Quit Extension Guard and stop browser monitoring?") ? .terminateNow : .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil)
        refresh()
        return true
    }
    func applicationDidBecomeActive(_ notification: Notification) { syncLogin(); refresh() }
    @objc func reveal() {
        guard authorize("Edit configuration") else { return }
        let panel = NSAlert()
        panel.messageText = "Extension configuration"
        panel.informativeText = "Changes require a new profile approval in System Settings. BlockAboutAddons restricts every Firefox extension."
        let scroll = NSScrollView(frame: NSMakeRect(0,0,480,300))
        scroll.hasVerticalScroller = true
        let editor = NSTextView(frame: scroll.contentView.bounds)
        editor.isRichText = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        editor.string = (try? String(contentsOf: config, encoding: .utf8)) ?? ""
        scroll.documentView = editor
        panel.accessoryView = scroll
        panel.addButton(withTitle: "Save and Review")
        panel.addButton(withTitle: "Cancel")
        guard panel.runModal() == .alertFirstButtonReturn else { return }
        let candidate = folder.appendingPathComponent(UUID().uuidString + ".json")
        let preview = folder.appendingPathComponent(UUID().uuidString + ".mobileconfig")
        defer {
            try? FileManager.default.removeItem(at: candidate)
            try? FileManager.default.removeItem(at: preview)
        }
        do {
            let data = Data(editor.string.utf8)
            try data.write(to: candidate, options: .atomic)
            try compileProfile(candidate, preview)
            try data.write(to: config, options: .atomic)
            refresh()
            if toggle.isEnabled { pending = NSWorkspace.shared.open(profile) }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not save configuration"
            alert.informativeText = "Check the JSON, extension IDs and store URLs."
            alert.runModal()
        }
    }

    private func compileProfile(_ source: URL, _ output: URL) throws {
        let process = Process()
        process.executableURL = Bundle.main.resourceURL!.appendingPathComponent("guard-mac")
        process.arguments = ["generate",source.path,output.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
    }

    private var cachedConfig: Data?
    private var cachedProfile: Data?

    // F_GETLK queries Firefox's existing write lock without taking it.
    private func owner(_ directory: URL) -> pid_t? {
        let fd = open(directory.appendingPathComponent(".parentlock").path, O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var lock = flock()
        lock.l_type = Int16(F_WRLCK)
        lock.l_whence = Int16(SEEK_SET)
        guard fcntl(fd, F_GETLK, &lock) == 0, lock.l_type == Int16(F_WRLCK) else { return nil }
        return lock.l_pid
    }

    private func verifyFirefox(_ payload: [String:Any]) throws -> Bool {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "org.mozilla.firefox")
        let file = URL(fileURLWithPath: "/Library/Managed Preferences/org.mozilla.firefox.plist")
        guard apps.count == 1, let firefox = apps.first,
              let started = firefox.launchDate, firefox.isFinishedLaunching,
              let changed = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              started > changed,
              let targets = payload["ExtensionSettings"] as? [String:Any], !targets.isEmpty else { return false }
        let profiles = folder.deletingLastPathComponent().appendingPathComponent("Firefox/Profiles")
        let dirs = try FileManager.default.contentsOfDirectory(at: profiles, includingPropertiesForKeys: nil)
        let locked = dirs.filter { owner($0) == firefox.processIdentifier }
        guard locked.count == 1, let dir = locked.first else { return false }
        let data = try Data(contentsOf: dir.appendingPathComponent("extensions.json"))
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String:Any],
              let addons = root["addons"] as? [[String:Any]] else { return false }
        for id in targets.keys {
            guard let addon = addons.first(where: { $0["id"] as? String == id && $0["visible"] as? Bool == true }),
                  addon["type"] as? String == "extension",
                  addon["active"] as? Bool == true,
                  addon["userDisabled"] as? Bool == false,
                  addon["appDisabled"] as? Bool == false,
                  addon["softDisabled"] as? Bool == false,
                  let path = addon["path"] as? String,
                  FileManager.default.fileExists(atPath: path) else { return false }
        }
        return !firefox.isTerminated && owner(dir) == firefox.processIdentifier
    }

    func generate() throws -> [[String:Any]] {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let resources = Bundle.main.resourceURL!
        if !fm.fileExists(atPath: config.path) {
            let source = resources.appendingPathComponent("extension-ids.json")
            guard var entries = (try JSONSerialization.jsonObject(with: Data(contentsOf: source)) as? [String:Any])?["extensions"] as? [[String:Any]] else { throw CocoaError(.fileReadCorruptFile) }
            let domains = ["chrome":"com.google.Chrome","edge":"com.microsoft.edgemac","brave":"com.brave.Browser","firefox":"org.mozilla.firefox"]
            entries = entries.map { entry in
                entry.filter { key, _ in
                    guard let domain = domains[key] else { return true }
                    return NSWorkspace.shared.urlForApplication(withBundleIdentifier: domain) != nil
                }
            }
            try JSONSerialization.data(withJSONObject: ["extensions":entries], options: [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]).write(to: config, options: .atomic)
        }
        let input = try Data(contentsOf: config)
        let existing = try? Data(contentsOf: profile)
        if cachedConfig != input || cachedProfile != existing || existing == nil {
            try compileProfile(config, profile)
            cachedProfile = try Data(contentsOf: profile)
            cachedConfig = input
        }
        guard let output = cachedProfile,
              let root = try PropertyListSerialization.propertyList(from: output, format: nil) as? [String:Any],
              let payloads = root["PayloadContent"] as? [[String:Any]] else { throw CocoaError(.fileReadCorruptFile) }
        return payloads
    }

    @discardableResult func refresh() -> Bool {
        syncQuitLock()
        status.textColor = .systemOrange
        status.stringValue = "●  Verification incomplete"
        toggle.isEnabled = false
        do {
            let payloads = try generate()
            var matched = true
            var present = false
            for payload in payloads {
                let domain = payload["PayloadType"] as! String
                let prefs = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
                let file = URL(fileURLWithPath: "/Library/Managed Preferences/\(domain).plist")
                var managed = [String:Any]()
                if FileManager.default.fileExists(atPath: file.path) {
                    guard let values = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String:Any] else { throw CocoaError(.fileReadCorruptFile) }
                    managed = values
                }
                CFPreferencesAppSynchronize(domain as CFString)
                for key in ["ExtensionInstallForcelist","ExtensionSettings","EnterprisePoliciesEnabled","BlockAboutAddons"] {
                    let effective = CFPreferencesCopyAppValue(key as CFString, domain as CFString)
                    let actual: Any? = managed[key] ?? effective
                    if actual != nil || prefs[key] != nil { present = true }
                    if let expected = payload[key] as? NSObject {
                        if (managed[key] == nil && !CFPreferencesAppValueIsForced(key as CFString, domain as CFString)) || !expected.isEqual(actual) || (effective != nil && !expected.isEqual(effective)) { matched = false }
                    } else if actual != nil { matched = false }
                }
            }
            toggle.isEnabled = true
            toggle.state = present || pending ? .on : .off
            if present { pending = false }
            if matched {
                if payloads.count == 1, payloads[0]["PayloadType"] as? String == "org.mozilla.firefox" {
                    if (try? verifyFirefox(payloads[0])) == true {
                        status.textColor = .systemGreen
                        status.stringValue = "●  On · Firefox"
                        detail.stringValue = "Managed policy matches. Firefox started after installation and the selected extensions are active in the running profile."
                    } else {
                        detail.stringValue = "Fully quit Firefox (⌘Q) and reopen it. Check about:policies and about:addons if the running profile or an extension cannot be verified."
                    }
                } else {
                    detail.stringValue = "Managed settings match. Automatic verification currently supports Firefox alone."
                }
            } else if present || pending {
                detail.stringValue = "Review Extension Guard (local) in System Settings → General → Device Management. Existing or pending policies may conflict. Remove only our profile."
            } else {
                status.textColor = .systemRed
                status.stringValue = "●  Off"
                detail.stringValue = "No configured management settings detected. Turn on to review the profile in System Settings. Restart browsers after changes."
            }
            return matched
        } catch {
            detail.stringValue = "Check extension-ids.json. For recovery, remove Extension Guard (local) in Device Management. " + error.localizedDescription
            return false
        }
    }

    @objc func change() {
        let enable = toggle.state == .on
        refresh()
        guard toggle.isEnabled, authorize("Change extension protection") else { return }
        if enable {
            guard toggle.state == .off else { return }
            pending = NSWorkspace.shared.open(profile)
            refresh()
        } else {
            pending = false
            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Profiles-Settings.extension")!)
            refresh()
            detail.stringValue = "Remove only Extension Guard (local) in Device Management and authenticate. Restart browsers. Removal may uninstall forced extensions."
        }
    }
    @objc func verify() { refresh() }
}
let app = NSApplication.shared
let delegate = GuardWindow()
app.delegate = delegate
app.setActivationPolicy(.accessory)
let menu = NSMenu()
let appItem = menu.addItem(withTitle: "Extension Guard", action: nil, keyEquivalent: "")
let commands = NSMenu(title: "Extension Guard")
commands.addItem(withTitle: "Hide Extension Guard", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
commands.addItem(.separator())
commands.addItem(withTitle: "Quit Extension Guard…", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
appItem.submenu = commands
app.mainMenu = menu
app.run()
