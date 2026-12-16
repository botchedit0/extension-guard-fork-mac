package main

import (
	"strings"
	"testing"
)

func TestProfile(t *testing.T) {
	c := config{Extensions: []extension{{Name: "test", Chrome: target{ExtensionID: strings.Repeat("a", 32)}}}}
	p, err := profile(c)
	if err != nil {
		t.Fatal(err)
	}
	if p["PayloadRemovalDisallowed"] != false {
		t.Fatal("profile must be removable")
	}
	if len(p["PayloadContent"].([]any)) != 1 {
		t.Fatal("unexpected browser payload")
	}
	s, err := encode(p)
	if err != nil || !strings.Contains(s, "ExtensionInstallForcelist") {
		t.Fatal(s, err)
	}
}
func TestInvalid(t *testing.T) {
	for _, id := range []string{"bad", strings.Repeat("z", 32)} {
		if _, err := profile(config{Extensions: []extension{{Chrome: target{ExtensionID: id}}}}); err == nil {
			t.Fatal("accepted invalid ID")
		}
	}
}
func TestDisabled(t *testing.T) {
	if _, err := profile(config{Extensions: []extension{{Disabled: true, Chrome: target{ExtensionID: strings.Repeat("a", 32)}}}}); err == nil {
		t.Fatal("accepted empty profile")
	}
}
func TestEscape(t *testing.T) {
	s, err := encode(dict{"a&b": "<tag>"})
	if err != nil || !strings.Contains(s, "a&amp;b") || !strings.Contains(s, "&lt;tag&gt;") {
		t.Fatal(s, err)
	}
}

func TestFirefoxPolicy(t *testing.T) {
	addon := target{AddonID: "blocknsfw@extension.local", InstallURL: "https://addons.mozilla.org/firefox/downloads/latest/blocknsfw-porn-adult-content/latest.xpi"}
	item := extension{Name: "BlockNSFW", Firefox: addon}
	p, err := profile(config{Extensions: []extension{item}})
	if err != nil {
		t.Fatal(err)
	}
	payload := p["PayloadContent"].([]any)[0].(dict)
	rule := payload["ExtensionSettings"].(dict)[addon.AddonID].(dict)
	if payload["EnterprisePoliciesEnabled"] != true || rule["installation_mode"] != "force_installed" || rule["install_url"] != addon.InstallURL || len(rule) != 2 {
		t.Fatal(payload)
	}
	if _, err := profile(config{Extensions: []extension{item, item}}); err == nil {
		t.Fatal("duplicate accepted")
	}
	item.Firefox.AddonID = "*"
	if _, err := profile(config{Extensions: []extension{item}}); err == nil {
		t.Fatal("wildcard accepted")
	}
}

func TestManagerLockOptIn(t *testing.T) {
	c := config{Extensions: []extension{{Firefox: target{AddonID: "test@example.org", InstallURL: "https://addons.mozilla.org/example.xpi"}, Chrome: target{ExtensionID: strings.Repeat("a", 32)}}}}
	for _, enabled := range []bool{false, true} {
		c.BlockAboutAddons = enabled
		p, err := profile(c)
		if err != nil {
			t.Fatal(err)
		}
		for _, item := range p["PayloadContent"].([]any) {
			payload := item.(dict)
			_, has := payload["BlockAboutAddons"]
			if has != (enabled && payload["PayloadType"] == "org.mozilla.firefox") || (has && payload["BlockAboutAddons"] != true) {
				t.Fatal(payload)
			}
		}
	}
}
