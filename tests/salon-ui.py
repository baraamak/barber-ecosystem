"""Browser test using only mocked Supabase; no mail or real account sent."""
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from threading import Thread
from pathlib import Path
from functools import partial
from playwright.sync_api import sync_playwright
import os,re
shop="8bd30000-0000-4000-8000-000000000001"
root=Path(__file__).resolve().parents[1]/"preview"
fixture="""<!doctype html><html lang=ar dir=rtl><link rel=stylesheet href=/salon.css><body><main id=root><form><select></select><textarea></textarea><input type=checkbox><button type=submit>حفظ</button></form><p role=status></p><div id=salonShare></div></main><script type=module>
import {mountSalonOwner} from '/salon-directory.js';
const record={id:'SHOP',name:'صالون الاختبار',description:'',enabled:false};
const db={rpc:async(n,a)=>{if(n==='salon_settings')return {data:[record]};if(n==='salon_publish'){record.description=a.intro;record.enabled=a.enabled;return {data:null}}}};
await mountSalonOwner(db,document.getElementById('root'))();</script></body></html>""".replace("SHOP",shop)
class Handler(SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path=="/owner-test":
            self.send_response(200);self.send_header("Content-Type","text/html; charset=utf-8");self.end_headers();self.wfile.write(fixture.encode());return
        super().do_GET()
    def log_message(self,*args):pass
server=ThreadingHTTPServer(("127.0.0.1",0),partial(Handler,directory=str(root)))
Thread(target=server.serve_forever,daemon=True).start()
base=f"http://127.0.0.1:{server.server_port}"
mock="""export function createClient(){return {rpc:async(n,a)=>{if(n==='salon_directory')return {data:[{id:'SHOP',name:'صالون الاختبار',cities:['Istanbul'],branch_count:1,description:'وصف'}]};if(n==='salon_page')return {data:{id:'SHOP',name:'صالون الاختبار',description:'مرحباً',branches:[{name:'الفرع الرئيسي',address:'عنوان عام',city:'Istanbul',services:[{name:'Haircut',price:1000,currency:'TRY',duration:30}]}],rewards:[{kind:'fixed',currency:'TRY',value:200,visits:1,days:30,min_total:800}]}};return {data:[]}},auth:{getSession:async()=>({data:{session:null}}),onAuthStateChange:()=>{},signInWithOtp:async(a)=>{window.sent=a;return {data:{},error:null}}}}}""".replace("SHOP",shop)
with sync_playwright() as p:
    browser=p.chromium.launch(**({"executable_path":os.environ["CHROMIUM_PATH"]} if os.environ.get("CHROMIUM_PATH") else {}),args=["--no-sandbox"])
    page=browser.new_page(viewport={"width":390,"height":844})
    errors=[]
    page.on("pageerror",lambda e:errors.append(str(e)))
    page.route("**/supabase.js",lambda route:route.fulfill(status=200,content_type="application/javascript",body=mock))
    page.goto(base+"/salon.html")
    page.get_by_role("link",name="عرض الصالون").click()
    page.get_by_role("heading",name="صالون الاختبار").wait_for()
    assert "Haircut" in page.locator("body").inner_text()
    assert "800" in page.locator("body").inner_text() or "٨٠٠" in page.locator("body").inner_text()
    assert page.evaluate("document.documentElement.scrollWidth<=innerWidth")
    page.get_by_role("link",name="اطلع على المواعيد واحجز").click()
    page.wait_for_url(re.compile(r"auth.html\?shop="))
    page.locator("#quickPanel").wait_for(state="visible")
    page.locator("#quickName").fill("براء")
    page.locator("#quickEmail").fill("demo@example.invalid")
    page.locator("#quickSubmit").click()
    page.wait_for_function("window.sent")
    assert page.evaluate("window.sent.options.shouldCreateUser")
    assert page.evaluate("window.sent.options.data.account_type")=="customer"
    assert page.evaluate("JSON.parse(localStorage.getItem('barber.pendingSalon.v2')).id")==shop
    page.get_by_role("button",name="لدي حساب بكلمة مرور / أنا حلاق أو مدير").click()
    assert page.locator("#password").is_visible()
    page.goto(base+"/owner-test")
    page.locator("textarea").fill("تعريف بالمحل")
    page.locator("input[type=checkbox]").check()
    page.locator("button[type=submit]").click()
    page.locator("canvas").wait_for()
    assert "shop="+shop in page.locator("#salonShare input").input_value()
    assert page.get_by_role("link",name="تنزيل QR للطباعة").get_attribute("href").startswith("data:image/png;base64,")
    page.locator("input[type=checkbox]").uncheck()
    page.locator("button[type=submit]").click()
    page.locator("canvas").wait_for(state="detached")
    assert not errors,errors
    print("PASS: guest browsing, salon-specific route, passwordless signup request, QR generation/download, hide page, mobile viewport, no JS errors")
    browser.close()
server.shutdown()
