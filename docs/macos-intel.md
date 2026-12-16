# Intel macOS companion (experimental)

This is a separate configuration-profile companion, not a port of the Windows service or Wails UI. It does not monitor or restore deleted profiles, block other browsers or enforce schedules. Install only on a Mac you administer. No SIP or Gatekeeper changes are required.

## Build
Install Go at the version required by go.mod. From the repository root:
```sh
go test ./cmd/guard-mac
CGO_ENABLED=0 GOOS=darwin GOARCH=amd64 go build -o guard-mac ./cmd/guard-mac
file guard-mac
```

Review extension-ids.json first. The sample Sieve ID is a placeholder; use actual store IDs, and remove entries you do not want enforced. Verify the Firefox add-on ID against the actual installed add-on. This companion ignores schedules, domain and app blocking, and only uses enabled extension records with explicit per-browser targets.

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

No live macOS validation has been performed. Do not regard this experimental companion as a complete or tamper-proof port.
