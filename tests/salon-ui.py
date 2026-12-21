"""Browser test using only mocked Supabase; no mail or real account sent."""
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from threading import Thread
from pathlib import Path
from functools import partial
from playwright.sync_api import sync_playwright
import os,re
shop="8bd30000-0000-4000-8000-000000000001"
branch="8bd40000-0000-4000-8000-000000000001"
root=Path(__file__).resolve().parents[1]/"preview"
fixture="""<!doctype html><html lang=ar dir=rtl><link rel=stylesheet href=/salon.css><body><main id=root><form><select></select><textarea></textarea><input type=checkbox><button type=submit>حفظ</button></form><p role=status></p><div id=salonShare></div></main><script type=module>
import {mountSalonOwner} from '/salon-directory.js';
const record={id:'SHOP',name:'صالون الاختبار',description:'',enabled:false};
const db={rpc:async(n,a)=>{if(n==='salon_settings')return {data:[record]};if(n==='salon_publish'){record.description=a.intro;record.enabled=a.enabled;return {data:null}}}};
await mountSalonOwner(db,document.getElementById('root'))();</script></body></html>""".replace("SHOP",shop)
presence_fixture="""<!doctype html><html lang=ar dir=rtl><link rel=stylesheet href=/salon.css><body><main id=root><form><select name=branch></select><select name=state></select><label>انتظار<input name=wait type=number></label><input name=note><select name=valid><option value=60>ساعة</option><option value=240>4 ساعات</option></select><input name=latitude type=number step=any><input name=longitude type=number step=any><button id=branchLocation type=button>موقع الفرع</button><button id=branchClearLocation type=button>إزالة</button><button type=submit>حفظ</button></form><p role=status></p></main><script type=module>
import {mountPresenceOwner} from '/branch-presence.js';
const record={id:'BRANCH',shop:'صالون الاختبار',branch:'الفرع الرئيسي',state:'unknown'};
const db={rpc:async(n,a)=>{if(n==='branch_presence_settings')return {data:[record]};if(n==='branch_presence_save'){window.saved=a;Object.assign(record,a);return {data:null}}}};
await mountPresenceOwner(db,document.getElementById('root'))();</script></body></html>""".replace("BRANCH",branch)
marketing_fixture="""<!doctype html><html lang=ar dir=rtl><link rel=stylesheet href=/salon.css><body><main id=root><button id=adRefresh>تحديث</button><form><select name=branch></select><select name=kind><option value=placement>ظهور</option><option value=rewards>هدايا</option></select><select name=radius><option value=2>2</option></select><select name=days><option value=7>7</option></select><button type=submit>إطلاق</button></form><p id=adEligibility></p><p role=status></p><div id=adCampaigns></div></main><script type=module>
import {mountMarketing} from '/marketing.js';
const data={branches:[{id:'BRANCH',shop:'صالون الاختبار',branch:'الفرع',eligible:true,reward_ready:true}],campaigns:[]};
const db={rpc:async(n,a)=>{if(n==='local_ad_settings')return {data};if(n==='local_ad_start'){window.adSaved=a;data.campaigns=[{id:'ad',branch_id:a.branch,shop:'صالون الاختبار',branch:'الفرع',kind:a.kind,radius_km:a.radius_km,ends_at:'2027-01-01T00:00:00Z',state:'active',impressions:2,clicks:1}];return {data:'ad'}};if(n==='local_ad_stop'){data.campaigns[0].state='stopped';return {data:null}}}};
await mountMarketing(db,document.getElementById('root'))();</script></body></html>""".replace("BRANCH",branch)
targeted_fixture="""<!doctype html><html lang=ar dir=rtl><link rel=stylesheet href=/salon.css><body><main id=root><button id=targetedRefresh>تحديث</button><form><select name=branch></select><select name=kind><option value=first_visit>زيارة أولى</option><option value=quiet_hours>هدوء</option></select><input name=percent type=number value=20><select name=days><option value=7>7</option></select><div id=quietFields hidden><input name=start_hour type=number value=10><input name=end_hour type=number value=14><input name=time_zone></div><button type=submit>إطلاق</button></form><p role=status></p><div id=targetedCampaigns></div></main><script type=module>
import {mountTargetedOffers} from '/targeted-offers.js';
const data={branches:[{id:'BRANCH',shop:'صالون الاختبار',branch:'الفرع',eligible:true}],campaigns:[]};
const db={rpc:async(n,a)=>{if(n==='booking_offer_settings')return {data};if(n==='booking_offer_start'){window.targetedSaved=a;data.campaigns=[{id:'targeted',shop:'صالون الاختبار',branch:'الفرع',kind:a.kind,percent:a.percent,start_hour:a.start_hour,end_hour:a.end_hour,time_zone:a.time_zone,ends_at:'2027-01-01T00:00:00Z',state:'active',bookings:3,completed:2,cancelled:1}];return {data:'targeted'}};if(n==='booking_offer_stop'){data.campaigns[0].state='stopped';return {data:null}}}};
await mountTargetedOffers(db,document.getElementById('root'))();</script></body></html>""".replace("BRANCH",branch)
class Handler(SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path in ("/owner-test","/presence-test","/marketing-test","/targeted-test"):
            self.send_response(200);self.send_header("Content-Type","text/html; charset=utf-8");self.end_headers();self.wfile.write((fixture if self.path=="/owner-test" else presence_fixture if self.path=="/presence-test" else marketing_fixture if self.path=="/marketing-test" else targeted_fixture).encode());return
        super().do_GET()
    def log_message(self,*args):pass
server=ThreadingHTTPServer(("127.0.0.1",0),partial(Handler,directory=str(root)))
Thread(target=server.serve_forever,daemon=True).start()
base=f"http://127.0.0.1:{server.server_port}"
mock="""export function createClient(){return {rpc:async(n,a)=>{if(n==='salon_nearby'){window.nearbyArgs=a;return {data:[{shop_id:'SHOP',branch_id:'BRANCH',shop:'صالون الاختبار',branch:'الفرع الرئيسي',city:'Istanbul',public_page:true,state:'wait',note:'انتظار بالداخل',wait_minutes:20,booking_available:true,distance_km:a.origin_lat==null?null:0.5},{shop_id:'SHOP',branch_id:'8bd40000-0000-4000-8000-000000000002',shop:'صالون غير متاح',branch:'فرع آخر',city:'Istanbul',public_page:true,state:'unavailable',note:'مغلق اليوم',booking_available:false,distance_km:null}]}};if(n==='local_ad_search')return {data:[{campaign_id:'test',shop_id:'SHOP',branch_id:'BRANCH',shop:'صالون الاختبار',branch:'الفرع الرئيسي',city:'Istanbul',public_page:true,state:'wait',note:'انتظار بالداخل',wait_minutes:20,booking_available:true,distance_km:0.5,promotion:[{kind:'fixed',currency:'TRY',value:200,visits:1,days:30,min_total:800}]}]};if(n==='salon_page')return {data:{id:'SHOP',name:'صالون الاختبار',description:'مرحباً',branches:[{id:'BRANCH',state:'wait',wait_minutes:20,note:'انتظار بالداخل',name:'الفرع الرئيسي',address:'عنوان عام',city:'Istanbul',services:[{name:'Haircut',price:1000,currency:'TRY',duration:30}]}],rewards:[{kind:'fixed',currency:'TRY',value:200,visits:1,days:30,min_total:800}]}};return {data:[]}},auth:{getSession:async()=>({data:{session:null}}),onAuthStateChange:()=>{},signInWithOtp:async(a)=>{window.sent=a;return {data:{},error:null}}}}}""".replace("SHOP",shop).replace("BRANCH",branch)
with sync_playwright() as p:
    browser=p.chromium.launch(**({"executable_path":os.environ["CHROMIUM_PATH"]} if os.environ.get("CHROMIUM_PATH") else {}),args=["--no-sandbox"])
    context=browser.new_context(viewport={"width":390,"height":844},geolocation={"latitude":41.021,"longitude":28.981},permissions=["geolocation"])
    page=context.new_page()
    errors=[]
    page.on("pageerror",lambda e:errors.append(str(e)))
    page.route("**/supabase.js",lambda route:route.fulfill(status=200,content_type="application/javascript",body=mock))
    page.goto(base+"/salon.html")
    page.locator(".branch-card").first.wait_for()
    assert page.locator(".branch-card").count()==2
    assert page.locator('[data-ad-slot="bottom"]').count()==1
    assert page.locator('[data-ad-slot="bottom"]').evaluate("(el)=>el.getBoundingClientRect().top>=document.querySelector('.salon-shell').getBoundingClientRect().bottom")
    assert "غير متاح الآن" in page.locator(".branch-card").last.inner_text()
    assert "لا مواعيد منشورة" in page.locator(".branch-card").last.inner_text()
    page.get_by_role("button",name="استخدم موقعي").click()
    page.wait_for_function("window.nearbyArgs?.origin_lat===41.021")
    page.locator(".sponsored-card").wait_for()
    assert page.locator(".sponsored-card").count()==1
    assert page.get_by_text("إعلان ممول · تجريبي").is_visible()
    assert page.locator(".branch-card").count()==2
    assert "انتظار تقريبي: 20 دقيقة" in page.locator(".sponsored-card").inner_text()
    assert page.get_by_text("الموقع غير محدد",exact=False).is_visible()
    page.get_by_label("نطاق المسافة").select_option("1")
    page.wait_for_function("window.nearbyArgs?.radius_km===1")
    page.get_by_label("نطاق المسافة").select_option("5")
    page.wait_for_function("window.nearbyArgs?.radius_km===5")
    page.get_by_role("button",name="إلغاء تحديد الموقع").click()
    page.wait_for_function("window.nearbyArgs?.origin_lat===null")
    page.get_by_role("link",name="عرض الصالون").first.click()
    page.get_by_role("heading",name="صالون الاختبار").wait_for()
    assert "Haircut" in page.locator("body").inner_text()
    assert "انتظار تقريبي: 20 دقيقة" in page.locator("body").inner_text()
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
    assert page.evaluate("JSON.parse(localStorage.getItem('barber.pendingSalon.v2')).branch")==branch
    page.get_by_role("button",name="لدي حساب بكلمة مرور / أنا حلاق أو مدير").click()
    assert page.locator("#password").is_visible()
    page.goto(base+"/owner-test")
    page.locator("textarea").fill("تعريف بالمحل")
    page.locator("input[type=checkbox]").check()
    page.locator("button[type=submit]").click()
    page.locator("canvas").wait_for()
    assert "shop="+shop in page.locator("#salonShare input").input_value()
    assert "visit=1" in page.locator("#salonShare input").input_value()
    assert "auth.html" in page.locator("#salonShare input").input_value()
    assert page.get_by_role("link",name="تنزيل QR للطباعة").get_attribute("href").startswith("data:image/png;base64,")
    page.locator("input[type=checkbox]").uncheck()
    page.locator("button[type=submit]").click()
    page.locator("canvas").wait_for(state="detached")
    page.goto(base+"/presence-test")
    page.locator("select[name=branch]").select_option(branch)
    page.locator("select[name=state]").select_option("wait")
    page.locator("input[name=wait]").fill("25")
    page.locator("input[name=note]").fill("انتظار قصير")
    page.get_by_role("button",name="موقع الفرع").click()
    page.wait_for_function("Number(document.querySelector('[name=latitude]').value)===41.021")
    page.locator("button[type=submit]").click()
    page.wait_for_function("window.saved?.state==='wait'")
    assert page.evaluate("window.saved.wait_minutes")==25
    assert page.evaluate("window.saved.latitude")==41.021
    page.get_by_text("تم حفظ حالة الفرع وموقعه.").wait_for()
    assert page.locator("select[name=state]").is_enabled()
    page.goto(base+"/marketing-test")
    page.locator("select[name=kind]").select_option("rewards")
    page.locator("button[type=submit]").click()
    page.wait_for_function("window.adSaved?.kind==='rewards'")
    assert page.evaluate("window.adSaved.radius_km")==2
    page.get_by_text("تم إطلاق الحملة التجريبية بدون دفع.").wait_for()
    assert page.get_by_text("نقرات على الإعلان").is_visible()
    assert not page.locator("button[type=submit]").is_enabled()
    page.on("dialog",lambda d:d.accept())
    page.get_by_role("button",name="إنهاء الحملة").click()
    page.get_by_text("تم إنهاء الحملة.").wait_for()
    assert page.locator("button[type=submit]").is_enabled()
    page.goto(base+"/targeted-test")
    page.locator("select[name=kind]").select_option("quiet_hours")
    assert page.locator("#quietFields").is_visible()
    page.locator("input[name=time_zone]").fill("Europe/Istanbul")
    page.locator("button[type=submit]").click()
    page.get_by_text("تم إطلاق العرض. يطبّق على الحجوزات المؤهلة الجديدة.").wait_for()
    assert page.evaluate("window.targetedSaved.percent")==20
    assert page.evaluate("window.targetedSaved.start_hour")==10
    assert page.get_by_text("زيارات مدفوعة مكتملة").is_visible()
    page.get_by_role("button",name="إنهاء العرض").click()
    page.get_by_text("تم إنهاء العرض.").wait_for()
    assert not errors,errors
    print("PASS: guest browsing, salon-specific route, passwordless signup request, QR generation/download, hide page, mobile viewport, no JS errors")
    browser.close()
server.shutdown()

# Beta 0.25 growth browser tests use a separate isolated server and mocked data.
import subprocess,sys
subprocess.run([sys.executable,str(Path(__file__).with_name('growth-ui.py'))],check=True)
