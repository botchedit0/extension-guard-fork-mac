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
        let check = NSButton(title: "Verify…", target: self, action: #selector(verify))
        check.frame = NSMakeRect(326,18,114,34)
        [title,toggle,status,detail,edit,check].forEach { view.addSubview($0) }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        refresh()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidBecomeActive(_ notification: Notification) { refresh() }
    @objc func reveal() { NSWorkspace.shared.activateFileViewerSelecting([config]) }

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
        let process = Process()
        process.executableURL = resources.appendingPathComponent("guard-mac")
        process.arguments = ["generate",config.path,profile.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let root = try PropertyListSerialization.propertyList(from: Data(contentsOf: profile), format: nil) as? [String:Any],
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
                detail.stringValue = "Managed settings match. Restart each browser and choose Verify to check the extension controls."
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
    @objc func verify() {
        guard refresh(), let snapshot = try? Data(contentsOf: profile) else { return }
        let panel = NSAlert()
        panel.messageText = "Confirm browser enforcement"
        panel.informativeText = "After restarting every targeted browser, check about:policies or its policy page for every configured ID. Are all extensions active with Disable and Remove unavailable in every profile?"
        panel.addButton(withTitle: "Unverified")
        panel.addButton(withTitle: "I verified all")
        if panel.runModal() == .alertSecondButtonReturn, refresh(), (try? Data(contentsOf: profile)) == snapshot {
            status.textColor = .systemGreen
            status.stringValue = "●  On · confirmed manually"
            detail.stringValue = "Managed settings match and you confirmed browser controls. Recheck after changes."
        }
    }
}
let app = NSApplication.shared
let delegate = GuardWindow()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
