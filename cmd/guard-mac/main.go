// macOS companion: generates a removable, user-approved configuration profile.
// No privileged daemon, system security changes, or third-party dependencies.
package main

import (
 "encoding/json"
 "encoding/xml"
 "errors"
 "fmt"
 "os"
 "os/exec"
 "path/filepath"
 "regexp"
 "runtime"
 "sort"
 "strings"
)

const profileID = "com.extensionguard.local.mac"
type target struct {
 ExtensionID string `json:"extensionId"`
 UpdateURL string `json:"updateUrl"`
 AddonID string `json:"addonId"`
 InstallURL string `json:"installUrl"`
}
type extension struct {
 Name string
 Disabled bool
 Chrome, Edge, Brave, Firefox target
}
type config struct { Extensions []extension; BlockAboutAddons bool }
type dict map[string]any
type browser struct { domain, name, uuid string; selectTarget func(extension) target }
var browsers = []browser{
 {"com.google.Chrome","Chrome","67E64A5F-2210-46DB-B30C-8BB18DBDB311",func(e extension) target{return e.Chrome}},
 {"com.microsoft.Edge","Edge","67E64A5F-2210-46DB-B30C-8BB18DBDB312",func(e extension) target{return e.Edge}},
 {"com.brave.Browser","Brave","67E64A5F-2210-46DB-B30C-8BB18DBDB313",func(e extension) target{return e.Brave}},
 {"org.mozilla.firefox","Firefox","67E64A5F-2210-46DB-B30C-8BB18DBDB314",func(e extension) target{return e.Firefox}},
}
var chromiumID = regexp.MustCompile(`^[a-p]{32}$`)
func settings(c config, b browser) (dict,error) {
 out:=dict{}
 list:=[]string{}
 firefox:=dict{}
 for _,e:=range c.Extensions {
  if e.Disabled {continue}
  t:=b.selectTarget(e)
  if b.name=="Firefox" {
   if t.AddonID=="" && t.InstallURL=="" {continue}
   if strings.Contains(t.AddonID,"*") || strings.TrimSpace(t.AddonID)=="" || !strings.HasPrefix(t.InstallURL,"https://addons.mozilla.org/") {return nil,fmt.Errorf("%s: Firefox requires an add-on ID and HTTPS addons.mozilla.org URL",e.Name)}
   if _,exists:=firefox[t.AddonID];exists{return nil,fmt.Errorf("duplicate Firefox ID %s",t.AddonID)}
   firefox[t.AddonID]=dict{"installation_mode":"force_installed","install_url":t.InstallURL}
  } else {
   if t.ExtensionID=="" && t.UpdateURL=="" {continue}
   if !chromiumID.MatchString(t.ExtensionID) {return nil,fmt.Errorf("%s: invalid %s extension ID",e.Name,b.name)}
   allowed:="https://clients2.google.com/service/update2/crx"
   if b.name=="Edge" && t.UpdateURL=="https://edge.microsoft.com/extensionwebstorebase/v1/crx" {allowed=t.UpdateURL}
   if t.UpdateURL!="" && t.UpdateURL!=allowed {return nil,fmt.Errorf("%s: unsupported store URL for %s",e.Name,b.name)}
   entry:=t.ExtensionID+";"+allowed
   for _,v:=range list {if strings.HasPrefix(v,t.ExtensionID+";"){return nil,fmt.Errorf("duplicate %s ID %s",b.name,t.ExtensionID)}}
   list=append(list,entry)
  }
 }
 if len(list)>0 {out["ExtensionInstallForcelist"]=list}
 if len(firefox)>0 {out["EnterprisePoliciesEnabled"]=true;out["ExtensionSettings"]=firefox;if c.BlockAboutAddons {out["BlockAboutAddons"]=true}}
 return out,nil
}
func profile(c config)(dict,error){
 payloads:=[]any{}
 for _,b:=range browsers {
  s,err:=settings(c,b);if err!=nil{return nil,err};if len(s)==0{continue}
  s["PayloadType"]=b.domain
  s["PayloadIdentifier"]=profileID+"."+b.name
  s["PayloadUUID"]=b.uuid
  s["PayloadVersion"]=1
  s["PayloadDisplayName"]="Extension Guard — "+b.name
  payloads=append(payloads,s)
 }
 if len(payloads)==0{return nil,errors.New("no configured, enabled extensions")}
 return dict{"PayloadType":"Configuration","PayloadIdentifier":profileID,"PayloadUUID":"67E64A5F-2210-46DB-B30C-8BB18DBDB310","PayloadVersion":1,"PayloadScope":"System","PayloadDisplayName":"Extension Guard (local)","PayloadDescription":"Force-installs selected extensions. Remove this profile to turn protection off.","PayloadRemovalDisallowed":false,"PayloadContent":payloads},nil
}
func encode(v any)(string,error){
 switch x:=v.(type){
 case dict:
  keys:=[]string{};for k:=range x{keys=append(keys,k)};sort.Strings(keys)
  out:="<dict>";for _,k:=range keys{a,err:=encode(x[k]);if err!=nil{return "",err};out+="<key>"+escape(k)+"</key>"+a};return out+"</dict>",nil
 case string:return "<string>"+escape(x)+"</string>",nil
 case bool:if x{return "<true/>",nil};return "<false/>",nil
 case int:return fmt.Sprintf("<integer>%d</integer>",x),nil
 case []any:out:="<array>";for _,a:=range x{s,err:=encode(a);if err!=nil{return "",err};out+=s};return out+"</array>",nil
 case []string:out:="<array>";for _,a:=range x{out+="<string>"+escape(a)+"</string>"};return out+"</array>",nil
 default:return "",fmt.Errorf("unsupported plist value %T",v)
 }
}
func escape(s string)string{var b strings.Builder;xml.EscapeText(&b,[]byte(s));return b.String()}
func generate(configPath, output string)error{
 data,err:=os.ReadFile(configPath);if err!=nil{return err}
 var c config;if err=json.Unmarshal(data,&c);err!=nil{return err}
 p,err:=profile(c);if err!=nil{return err}
 s,err:=encode(p);if err!=nil{return err}
 data=[]byte("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">"+s+"</plist>\n")
 f,err:=os.CreateTemp(filepath.Dir(output),".guard-profile-*");if err!=nil{return err}
 defer os.Remove(f.Name())
 if _,err=f.Write(data);err!=nil{f.Close();return err};if err=f.Close();err!=nil{return err}
 return os.Rename(f.Name(),output)
}
func run(args []string)error{
 if len(args)==0{return errors.New("usage: guard-mac generate|on CONFIG OUTPUT.mobileconfig; guard-mac off|status")}
 switch args[0]{
 case "generate","on":
  if len(args)!=3{return errors.New("provide config JSON and output .mobileconfig path")}
  if !strings.HasSuffix(args[2],".mobileconfig"){return errors.New("output must end in .mobileconfig")}
  if args[0]=="on" && runtime.GOOS!="darwin"{return errors.New("on requires macOS")}
  if err:=generate(args[1],args[2]);err!=nil{return err}
  fmt.Println("Profile generated:",args[2])
  if args[0]=="on"{
   path,err:=filepath.Abs(args[2]);if err!=nil{return err}
   if err=exec.Command("/usr/bin/plutil","-lint",path).Run();err!=nil{return err}
   if err=exec.Command("/usr/bin/open",path).Run();err!=nil{return err}
   fmt.Println("Approve installation in System Settings > General > Device Management (older macOS: Profiles). Verify in browser policy page; not active until approved.")
  }
 case "off":
  if len(args)!=1 || runtime.GOOS!="darwin"{return errors.New("off requires macOS and no arguments")}
  fmt.Println("Remove 'Extension Guard (local)' in Device Management / Profiles. Restart browsers and verify policy removal. Forced extensions may be uninstalled by browser.")
  return exec.Command("/usr/bin/open","-a","System Preferences").Run()
 case "status":
  if len(args)!=1 || runtime.GOOS!="darwin"{return errors.New("status requires macOS and no arguments")}
  cmd:=exec.Command("/usr/bin/profiles","list","-type","configuration");cmd.Stdout=os.Stdout;cmd.Stderr=os.Stderr
  fmt.Println("Profile listing (may require sudo for device scope). Check",profileID,"and confirm effective policies in browser; listing alone is not proof.")
  return cmd.Run()
 default:return errors.New("unknown command")
 }
 return nil
}
func main(){if err:=run(os.Args[1:]);err!=nil{fmt.Fprintln(os.Stderr,err);os.Exit(1)}}
