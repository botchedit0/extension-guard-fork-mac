import Cocoa
import CommonCrypto
import Security

struct GuardPassword {
    private static let key: [String:Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.extensionguard.local.app",
        kSecAttrAccount as String: "Extension Guard settings"
    ]

    static func read() throws -> Data? {
        var query = key
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data, data.count == 48 else {
            throw CocoaError(.fileReadNoPermission)
        }
        return data
    }

    static func derive(_ password: String, salt: [UInt8]) throws -> Data {
        var hash = [UInt8](repeating: 0, count: 32)
        let status = password.withCString {
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), $0, password.utf8.count,
                                  salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                  600_000, &hash, 32)
        }
        guard status == kCCSuccess else { throw CocoaError(.fileWriteUnknown) }
        return Data(salt + hash)
    }

    static func matches(_ password: String, _ stored: Data) throws -> Bool {
        guard stored.count == 48 else { return false }
        let check = try derive(password, salt: Array(stored.prefix(16)))
        return zip(check, stored).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    static func save(_ password: String, replacing: Bool) throws {
        var salt = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, 16, &salt) == errSecSuccess else {
            throw CocoaError(.fileWriteUnknown)
        }
        let values = [kSecValueData as String: try derive(password, salt: salt)]
        let status = replacing ? SecItemUpdate(key as CFDictionary, values as CFDictionary)
            : SecItemAdd(key.merging(values) { _, new in new } as CFDictionary, nil)
        guard status == errSecSuccess else { throw CocoaError(.fileWriteNoPermission) }
    }
}

extension GuardWindow {
    private func message(_ title: String, _ body: String) {
        let panel = NSAlert()
        panel.messageText = title
        panel.informativeText = body
        panel.runModal()
    }

    private func prompt(_ title: String, new: Bool) -> String? {
        let panel = NSAlert()
        panel.messageText = title
        panel.informativeText = new ? "Use at least 8 characters. This password protects actions inside Extension Guard." : "Enter your separate Extension Guard password."
        let field = NSSecureTextField(frame: NSMakeRect(0, new ? 36 : 0, 300, 26))
        field.placeholderString = new ? "New password" : "Password"
        let confirm = NSSecureTextField(frame: NSMakeRect(0,0,300,26))
        confirm.placeholderString = "Repeat password"
        let view = NSView(frame: NSMakeRect(0,0,300,new ? 62 : 26))
        view.addSubview(field)
        if new {
            view.addSubview(confirm)
            field.nextKeyView = confirm
        }
        panel.accessoryView = view
        panel.addButton(withTitle: new ? "Save Password" : "Unlock")
        panel.addButton(withTitle: "Cancel")
        panel.window.initialFirstResponder = field
        guard panel.runModal() == .alertFirstButtonReturn else { return nil }
        if new && (field.stringValue.count < 8 || field.stringValue != confirm.stringValue) {
            message("Password unchanged", "Enter the same password twice using at least 8 characters.")
            return nil
        }
        return field.stringValue
    }

    func authorize(_ reason: String, changePassword: Bool = false) -> Bool {
        do {
            let stored = try GuardPassword.read()
            if let stored = stored {
                guard let password = prompt(reason, new: false) else { return false }
                guard try GuardPassword.matches(password, stored) else {
                    message("Incorrect password", "No changes were made.")
                    return false
                }
            }
            if stored == nil || changePassword {
                guard let password = prompt(stored == nil ? "Set Extension Guard password" : "Change password", new: true) else { return false }
                try GuardPassword.save(password, replacing: stored != nil)
                message("Password saved", "Use this password each time you change settings.")
                return false
            }
            return true
        } catch {
            message("Settings locked", "Could not access the password in your login Keychain. Check Keychain access and try again.")
            return false
        }
    }

    @objc func passwordSettings() {
        _ = authorize("Change password", changePassword: true)
    }

    private static let modeKey = "stopOtherBrowsersOnLaunch"

    func configureBrowserMode() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willLaunchApplicationNotification, NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
            center.addObserver(self, selector: #selector(browserEvent(_:)), name: name, object: nil)
        }
        setBrowserMode(UserDefaults.standard.bool(forKey: Self.modeKey))
    }

    @objc func changeBrowserMode() {
        let enable = browserSwitch.state == .on
        browserSwitch.state = stoppingBrowsers ? .on : .off
        if enable {
            let prompt = NSAlert()
            prompt.alertStyle = .warning
            prompt.messageText = "Force quit other browsers?"
            prompt.informativeText = "Save your work first. Safari, Chrome, Edge, Brave and other recognized browsers will close without asking, now and whenever they launch. Unsaved work can be lost. Firefox stays open. Extension Guard must keep running. Closing this window keeps the app in the menu bar."
            prompt.addButton(withTitle: "Cancel")
            prompt.addButton(withTitle: "Turn On")
            guard prompt.runModal() == .alertSecondButtonReturn else { return }
        }
        guard authorize("Change browser blocking") else { return }
        UserDefaults.standard.set(enable, forKey: Self.modeKey)
        setBrowserMode(enable)
    }

    private func setBrowserMode(_ enabled: Bool) {
        stoppingBrowsers = enabled
        browserSwitch.state = enabled ? .on : .off
        browserNote.stringValue = enabled ? "On · Force quits supported browsers while this app runs." : "Off · Firefox always stays open."
        if enabled {
            for app in NSWorkspace.shared.runningApplications { stopIfNeeded(app) }
        }
    }

    @objc private func browserEvent(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        stopIfNeeded(app)
    }

    private func stopIfNeeded(_ app: NSRunningApplication) {
        guard stoppingBrowsers, !app.isTerminated, let id = app.bundleIdentifier,
              Self.browserIDs.contains(id) else { return }
        if !app.forceTerminate() && !app.isTerminated {
            browserNote.stringValue = "Could not close " + (app.localizedName ?? id) + ". Check the browser."
        }
    }
}

extension GuardWindow {
    // Exact identifiers only. URL handlers may also be non-browser apps.
    // Reference: apple/password-manager-resources, browser distribution information.
    private static let browserIDs: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview",
        "org.torproject.torbrowser", "net.mullvad.mullvadbrowser",
        "net.librewolf.librewolf", "net.waterfox.waterfox", "app.zen-browser.zen",
        "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
        "org.chromium.Chromium", "net.imput.helium",
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
        "com.microsoft.edgemac", "com.microsoft.edgemac.Beta", "com.microsoft.edgemac.Dev", "com.microsoft.edgemac.Canary",
        "com.brave.Browser", "com.brave.Browser.beta", "com.brave.Browser.nightly",
        "com.vivaldi.Vivaldi", "com.vivaldi.Vivaldi.snapshot",
        "com.operasoftware.Opera", "com.operasoftware.OperaGX", "com.operasoftware.OperaAir",
        "com.operasoftware.OperaNext", "com.operasoftware.OperaDeveloper",
        "com.operasoftware.OperaNeon", "com.operasoftware.OperaNeonDeveloper",
        "company.thebrowser.Browser", "company.thebrowser.dia",
        "com.duckduckgo.macos.browser", "com.kagi.kagimacOS", "com.kagi.kagimacOS.RC",
        "com.browseros.BrowserOS", "com.naver.Whale", "com.tencent.qqbrowserappmac",
        "org.ecosia.browser"
    ]
}
