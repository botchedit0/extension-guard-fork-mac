# Intel macOS companion (experimental)

This is a separate configuration-profile companion, not a port of the Windows service or Wails UI. It does not monitor or restore deleted profiles, block other browsers or enforce schedules. Install only on a Mac you administer. No SIP or Gatekeeper changes are required.

## Build
Install Go at the version required by go.mod. From the repository root:
```sh
go test ./cmd/guard-mac
CGO_ENABLED=0 GOOS=darwin GOARCH=amd64 go build -o guard-mac ./cmd/guard-mac
file guard-mac
```

Review extension-ids.json first. Use actual store IDs and remove entries you do not want enforced. Verify the Firefox add-on ID against the actual installed add-on. This companion ignores schedules, domain and app blocking, and only uses enabled extension records with explicit per-browser targets.

## On
```sh
./guard-mac on extension-ids.json "$HOME/Desktop/ExtensionGuard.mobileconfig"
```
Review and approve the profile in System Settings > General > Device Management (older macOS: System Preferences > Profiles). An unsigned profile may display a warning. Do not install if the preview differs from your intended settings. Restart the relevant browser and inspect chrome://policy, edge://policy, brave://policy or about:policies. Confirm the selected extension is installed and Disable/Remove are unavailable. Policy acceptance depends on browser version and management requirements, especially for off-store extensions.

## Off
```sh
./guard-mac off
```
Remove only the Extension Guard (local) profile in macOS settings. Restart the browsers and verify policies are gone. A browser may remove formerly forced extensions. Other management profiles must remain untouched.

## Status
```sh
sudo ./guard-mac status
```
This lists configuration profiles; it does not establish effective browser protection.

## Acceptance checklist
- Intel build reports x86_64.
- ON: profile installs, intended browser reports mandatory policies, selected extensions cannot be removed or disabled.
- OFF: remove profile, policy disappears, normal extension management returns.
- Repeat ON/OFF, restart the Mac, and test browser updates.
- Confirm unrelated profiles and browser settings remain unchanged.
- Confirm private browsing and other browser limitations are understood.

## Desktop app

Run `bash build-mac.sh` on Intel macOS with Swift and Go installed. Extract release/mac-intel/ExtensionGuard-Intel.zip and drag Extension Guard.app into Applications. The local build is ad hoc signed and has no notarization. Leave Gatekeeper enabled.

Choose Password to set a separate app password of at least eight characters. The app stores a salted PBKDF2 verifier in your login Keychain. Changing protection, editing settings, changing the password and changing the browser switch require unlocking each action. Refresh stays available. This protects the app interface only. Users with access to the account can edit files outside the app or reset the Keychain item. System Settings handles profile approval and removal independently.

Stop other browsers is independent of extension protection. Save work before enabling it. It force quits recognized running browsers and watches for launch and activation events. Unsaved work can be lost. Firefox stays open. Known browser IDs include Safari, Tor Browser, LibreWolf, Waterfox, Mullvad Browser, Zen, Chrome, Chromium, Brave, Edge, Vivaldi, Opera GX, Arc, Dia, Helium, Firefox Developer Edition and Nightly. Standard Firefox stays exempt, including any Librefox configuration that shares its ID. Other builds, embedded browsers and unrecognized apps can still run. Browsers may appear briefly before termination.

Closing the window keeps the app running in the menu bar. Click the shield and choose Open Extension Guard to reopen the controls. To prepare for a secure exam, choose Quit Extension Guard and authenticate before starting the exam client. Reopen the app after exiting the exam client. The Firefox policies remain installed. The app remembers the switch when relaunched. On macOS 13 and later, install the app in Applications and check Start in background at login. Unlock the change with your app password. Review System Settings → General → Login Items & Extensions if macOS needs approval. Login launch skips the window and exits if Stop other browsers is off. Require password to quit outside Examplify starts enabled, including when upgrading from the old manual setting. While the signed Examplify app is running, anyone may quit Guard without a password. Closing just the Examplify window may leave it running. After the process exits, Guard automatically resumes the saved preference. Settings remain password protected throughout. If the exam client closes Guard, reopen Guard after the exam to resume browser monitoring. Canceling or entering an incorrect password keeps monitoring active. Force Quit and macOS session shutdown remain available for recovery. Quitting the app stops browser monitoring until you reopen it or log in again with the login item enabled. Uncheck the option before uninstalling, or remove the login item in System Settings. The Firefox profile remains installed independently.

Configuration opens an editor for ~/Library/Application Support/Extension Guard/extension-ids.json. The first launch selects detected browsers from extension-ids.default.json. Add extension records using the same format, including explicit store IDs and URLs for each intended browser. Revisit this file after installing another browser. Save and Review opens a replacement profile for approval. Do not install over conflicting policies.

The switch opens macOS approval or removal. Red means no matching policy keys were detected. Amber requires review. Green is automatic for Firefox-only configurations. It requires matching managed settings, one running Firefox launched after the policy file changed, a unique profile lock held by that process under Firefox/Profiles, and active, visible extension records with installed files. The app checks every five seconds while visible and on activation. These signals infer enforcement. The app does not inspect Firefox menus or require Accessibility permission. Mixed browser configurations stay amber.

Fully quit Firefox with Command-Q before installing or removing the profile. Reopen Firefox after the change. Closing just a window may leave the previous policy in effect. Check about:policies and about:addons to verify live browser controls. If the top-level JSON setting `"blockAboutAddons": true` is present with Firefox targets, expect a blocked page for about:addons for all users and extensions. The Manage command may remain visible. To restore access, set the value to false, approve the replacement and restart Firefox. No background agent runs. The policy cannot lock every option inside an extension.

For recovery even if the app fails, open General → Device Management in System Settings. Select only Extension Guard (local), remove it and authenticate as prompted. Restart each browser and check the policy page and extension controls. Reinstall any removed extension from its store. To uninstall, then quit and trash the app and its Application Support folder. Deleting the app alone leaves the profile installed.
