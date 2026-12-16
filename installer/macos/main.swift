import Cocoa

final class GuardWindow: NSObject, NSApplicationDelegate {
    let window = NSWindow(contentRect: NSMakeRect(0,0,460,260), styleMask: [.titled,.closable,.miniaturizable], backing: .buffered, defer: false)
    let toggle = NSSwitch()
    let status = NSTextField(labelWithString: "")
    let detail = NSTextField(wrappingLabelWithString: "")
    let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Extension Guard")
    var config: URL { folder.appendingPathComponent("extension-ids.json") }
    var profile: URL { folder.appendingPathComponent("ExtensionGuard.mobileconfig") }
    var pending = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Extension Guard"
        let view = window.contentView!
        let title = NSTextField(labelWithString: "Extension protection")
        title.font = .systemFont(ofSize: 23, weight: .bold)
        title.frame = NSMakeRect(26,192,340,36)
        toggle.frame = NSMakeRect(380,199,52,26)
        toggle.target = self
        toggle.action = #selector(change)
        toggle.setAccessibilityLabel("Extension protection")
        status.frame = NSMakeRect(26,151,410,26)
        status.font = .systemFont(ofSize: 16, weight: .semibold)
        detail.frame = NSMakeRect(26,61,404,84)
        detail.textColor = .secondaryLabelColor
        detail.font = .systemFont(ofSize: 14)
        let edit = NSButton(title: "Configuration…", target: self, action: #selector(reveal))
        edit.frame = NSMakeRect(18,18,160,34)
        let check = NSButton(title: "Refresh", target: self, action: #selector(verify))
        check.frame = NSMakeRect(326,18,114,34)
        [title,toggle,status,detail,edit,check].forEach { view.addSubview($0) }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        refresh()
        let timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            if self?.window.isVisible == true { self?.refresh() }
        }
        timer.tolerance = 1
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidBecomeActive(_ notification: Notification) { refresh() }
    @objc func reveal() { NSWorkspace.shared.activateFileViewerSelecting([config]) }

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
            let process = Process()
            process.executableURL = resources.appendingPathComponent("guard-mac")
            process.arguments = ["generate",config.path,profile.path]
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
            cachedProfile = try Data(contentsOf: profile)
            cachedConfig = input
        }
        guard let output = cachedProfile,
              let root = try PropertyListSerialization.propertyList(from: output, format: nil) as? [String:Any],
              let payloads = root["PayloadContent"] as? [[String:Any]] else { throw CocoaError(.fileReadCorruptFile) }
        return payloads
    }

    @discardableResult func refresh() -> Bool {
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
                for key in ["ExtensionInstallForcelist","ExtensionSettings","EnterprisePoliciesEnabled"] {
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
        guard toggle.isEnabled else { return }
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
app.setActivationPolicy(.regular)
app.run()
