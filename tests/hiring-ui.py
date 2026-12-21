"""Role integration, rating and hiring forms using mocked data; no real submissions."""
from pathlib import Path
from http.server import ThreadingHTTPServer,SimpleHTTPRequestHandler
from threading import Thread
from functools import partial
from playwright.sync_api import sync_playwright
import os
root=Path(__file__).resolve().parents[1]/'preview'
fixture='''<!doctype html><html lang="ar" dir="rtl"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><link rel="stylesheet" href="/admin.css"><link rel="stylesheet" href="/hiring.css"><main id="root"></main><script type="module">import {createClient} from '/supabase.js';import {mountHiring} from '/hiring.js';await mountHiring(createClient(),document.querySelector('#root'),'shop_owner')();</script>'''
class Handler(SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith('/hiring-test'):
            self.send_response(200);self.send_header('Content-Type','text/html; charset=utf-8');self.end_headers();self.wfile.write(fixture.encode());return
        super().do_GET()
    def log_message(self,*args):pass
server=ThreadingHTTPServer(('127.0.0.1',0),partial(Handler,directory=str(root)))
Thread(target=server.serve_forever,daemon=True).start()
mock="""export function createClient(){
const role=new URLSearchParams(location.search).get('role')||'barber',location1={country:'Türkiye',province:'Istanbul',city:'Fatih',district:'Aksaray'},location2={country:'Türkiye',province:'Ankara',city:'Çankaya',district:''},candidate={id:'candidate',title:'Experienced barber',description:'Test bio',kind:'candidate',active:true,experience:7,job_type:'full_time',locations:[location1],barber:'Test barber',sponsored:true,sponsored_targets:[location1],rating:{total:2,average:4.5}},vacancy={id:'vacancy',kind:'vacancy',title:'Open job',description:'Full time',job_type:'full_time',experience:2,shop:'Test salon',branch:'Main',locations:[location1],contacted:false};
let data={posts:role==='barber'?[candidate]:[],branches:role==='shop_owner'?[{id:'branch',name:'Test salon / Main',location:location1}]:[],ads:[],interests:[],policy:{daily_rate:50,currency:'TRY'}},reviewed=false;
return {auth:{getSession:async()=>({data:{session:{user:{id:'actor',email:'test@example.invalid'}}}}),onAuthStateChange:()=>{},signOut:async()=>({})},from:()=>({select:()=>({eq:()=>({maybeSingle:async()=>({data:{id:'actor'}}),single:async()=>({data:{display_name:'Test',account_type:role}})})})}),
rpc:async(n,a={})=>{
if(n==='visit_review'){const row={appointment_id:'booking',barber:'Test barber',shop:'Test salon',service:'Haircut',completed_at:'2026-12-21',salon_stars:reviewed?4:null,barber_stars:reviewed?5:null};if(a.action==='list')return {data:[row]};if(a.action==='detail')return {data:row};if(a.action==='submit'){window.rating=a.payload;reviewed=true;return {data:{}}};if(a.action==='pending')return {data:null};if(a.action==='photo_settings')return {data:[]}}
if(n==='barber_rating'){if(a.action==='barber_list')return {data:{summary:{total:2,average:4.5,distribution:[0,0,0,1,1]},reviews:[{stars:5,comment:'Good service',shop:'Test salon',created_at:'2026-12-21'}]}};if(a.action==='customer_list')return {data:[{appointment_id:'booking',barber:'Test barber',shop:'Test salon',service:'Haircut',completed_at:'2026-12-21',stars:reviewed?5:null,comment:'Great'}]};if(a.action==='submit'){window.rating=a.payload;reviewed=true;return {data:{}}}}
if(n==='hiring'){const x=a.payload;switch(a.action){case 'settings':return {data};case 'locations':return {data:[location1,location2]};case 'search':window.lastSearch=x;return {data:[role==='barber'?vacancy:candidate]};case 'interest_send':window.interest=x;vacancy.contacted=true;return {data:{}};case 'save':window.post=x;data.posts=[{...candidate,...x,id:'candidate'}];return {data:{}};case 'ad_request':window.ad=x;data.ads=[{...x,state:'awaiting_payment',quoted_total:x.expected_total}];return {data:{}};case 'branch_location':window.branchLoc=x;return {data:{}}}}
if(n==='banner_pick')return {data:{source:'empty'}};if(n==='is_platform_super_admin'||n==='is_platform_ad_admin'||n==='marketing_preference')return {data:false};return {data:[]};
}}}"""
with sync_playwright() as p:
    b=p.chromium.launch(**({'executable_path':os.environ['CHROMIUM_PATH']} if os.environ.get('CHROMIUM_PATH') else {}),args=['--no-sandbox'])
    page=b.new_page(viewport={'width':390,'height':844})
    errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
    page.route('**/supabase.js',lambda r:r.fulfill(content_type='application/javascript',body=mock))
    base=f'http://127.0.0.1:{server.server_port}'
    page.goto(base+'/index.html?role=barber')
    page.get_by_role('button',name='تقييماتي',exact=True).click()
    page.get_by_text('Good service',exact=True).wait_for()
    assert page.get_by_text('★ 4.5 / 5 · 2 تقييم موثّق').is_visible()
    page.get_by_role('button',name='فرص العمل',exact=True).click()
    page.get_by_text('Open job',exact=True).wait_for()
    f=page.locator('#hiring form').first
    f.locator('[name=country]').fill('Türkiye');f.locator('[name=province]').fill('Istanbul');f.locator('[name=city]').fill('Fatih');f.locator('[name=district]').fill('Aksaray')
    f.get_by_role('button',name='بحث',exact=True).click();page.wait_for_function("window.lastSearch?.district==='Aksaray'")
    page.get_by_role('button',name='التقدم للوظيفة').click()
    page.locator('#hiring textarea[name=message]').fill('Interview please')
    page.get_by_role('button',name='إرسال الطلب').click()
    page.wait_for_function("window.interest?.id==='vacancy'")
    page.get_by_role('button',name='الترويج لإعلاني').click()
    page.get_by_role('button',name='+ إضافة منطقة أخرى').wait_for()
    page.get_by_role('button',name='+ إضافة منطقة أخرى').click()
    second=page.locator('#hiring .hiring-location-row').nth(1)
    second.locator('[name=country]').fill('Türkiye');second.locator('[name=province]').fill('Ankara');second.locator('[name=city]').fill('Çankaya')
    page.get_by_role('button',name='إرسال طلب الإعلان بانتظار الدفع').click()
    page.wait_for_function("window.ad?.targets?.length===2 && window.ad?.expected_total===350")
    page.get_by_role('button',name='إيقاف الطلب').wait_for()
    assert page.evaluate('document.documentElement.scrollWidth<=innerWidth')
    page.goto(base+'/index.html?role=customer')
    page.get_by_role('button',name='تقييم الحلاقة',exact=True).click()
    assert page.locator('nav button[data-page=hiring]').is_hidden()
    page.get_by_role('button',name='تقييم الزيارة').click()
    page.get_by_role('radio',name='تقييم الصالون · 4 من 5').click()
    page.get_by_role('radio',name='تقييم الحلاق · 5 من 5').click()
    page.get_by_label('ملاحظتك للحلاق').fill('Great')
    page.get_by_role('button',name='إرسال التقييم').click()
    page.wait_for_function("window.rating?.barber_stars===5 && window.rating?.salon_stars===4")
    page.get_by_role('button',name='تم',exact=True).click()
    page.get_by_text('الحلاق: ★ 5 / 5',exact=True).wait_for()
    page.goto(base+'/hiring-test?role=shop_owner')
    page.get_by_text('Experienced barber',exact=True).wait_for()
    assert page.get_by_text('إعلان ممول تجريبي',exact=True).is_visible()
    page.get_by_role('button',name='شواغر صالوناتي').click()
    page.get_by_role('button',name='حفظ موقع الفرع').wait_for()
    page.get_by_role('button',name='حفظ موقع الفرع').click();page.wait_for_function("window.branchLoc?.location?.district==='Aksaray'")
    assert not errors,errors
    print('PASS: real role navigation, verified rating UI, geographic filters, two target locations, quote and sponsored label, branch location form')
    b.close()
server.shutdown()
