package main
import ("testing";"strings")
func TestProfile(t *testing.T){
 c:=config{Extensions:[]extension{{Name:"test",Chrome:target{ExtensionID:strings.Repeat("a",32)}}}}
 p,err:=profile(c);if err!=nil{t.Fatal(err)}
 if p["PayloadRemovalDisallowed"]!=false{t.Fatal("profile must be removable")}
 if len(p["PayloadContent"].([]any))!=1{t.Fatal("unexpected browser payload")}
 s,err:=encode(p);if err!=nil||!strings.Contains(s,"ExtensionInstallForcelist"){t.Fatal(s,err)}
}
func TestInvalid(t *testing.T){
 for _,id:=range []string{"bad",strings.Repeat("z",32)}{
  if _,err:=profile(config{Extensions:[]extension{{Chrome:target{ExtensionID:id}}}});err==nil{t.Fatal("accepted invalid ID")}
 }
}
func TestDisabled(t *testing.T){
 if _,err:=profile(config{Extensions:[]extension{{Disabled:true,Chrome:target{ExtensionID:strings.Repeat("a",32)}}}});err==nil{t.Fatal("accepted empty profile")}
}
func TestEscape(t *testing.T){s,err:=encode(dict{"a&b":"<tag>"});if err!=nil||!strings.Contains(s,"a&amp;b")||!strings.Contains(s,"&lt;tag&gt;"){t.Fatal(s,err)}}
