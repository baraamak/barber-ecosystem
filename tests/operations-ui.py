"""Exercise owner controls, cashier-only account and anonymous paired tablet with mocked API."""
from http.server import ThreadingHTTPServer,SimpleHTTPRequestHandler
from threading import Thread
from pathlib import Path
from functools import partial
from playwright.sync_api import sync_playwright
import os
root=Path(__file__).resolve().parents[1]/'preview'
branch='8bd40000-0000-4000-8000-000000000001'
code='8bd60000-0000-4000-8000-000000000001'
key='8bd60000-0000-4000-8000-000000000002'
common="""const branch='BRANCH', code='CODE', key='KEY';
const overview={shop:'Salon Test',branch:'Main',time_zone:'Europe/Istanbul',today:'2026-12-21',tomorrow:'2026-12-22',generated_at:'2026-12-21T06:00:00Z',barbers:[{barber_id:'b1',barber:'Barber A'},{barber_id:'b2',barber:'Barber B'}],events:[{barber_id:'b1',barber:'Barber A',starts_at:'2026-12-21T10:00:00Z',ends_at:'2026-12-21T10:30:00Z',service:'Haircut',state:'confirmed'},{barber_id:'b2',barber:'Barber B',starts_at:'2026-12-22T10:00:00Z',ends_at:'2026-12-22T10:30:00Z',service:'Beard',state:'available'}]};
const bs=[{id:branch,name:'Main',shop:'Salon Test',time_zone:'Europe/Istanbul'}];
const cashier={...overview,totals:[{currency:'TRY',gross:1000,discount:200,paid:800,receipt_count:1}],appointments:[{id:'a1',starts_at:'2026-12-21T10:00:00Z',ends_at:'2026-12-21T10:30:00Z',status:'confirmed',customer:'Customer one',barber:'Barber A',service:'Haircut',booking_price:1000,booking_currency:'TRY'}],receipts:[{id:'a2',completed_at:'2026-12-21T08:00:00Z',customer:'Customer two',barber:'Barber B',service:'Haircut',currency:'TRY',gross:1000,discount:200,paid:800}]};
""".replace('BRANCH',branch).replace('CODE',code).replace('KEY',key)
fixture="""<!doctype html><html lang=ar dir=rtl><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1"><link rel=stylesheet href=/theme.css><link rel=stylesheet href=/salon.css><link rel=stylesheet href=/operations.css><body><main id=root></main><script type=module>import {mountOpsOwner} from '/branch-operations.js';"""+common+"""
const data={branches:bs,invites:[],cashiers:[],devices:[]};
const db={rpc:async(n,a)=>{if(n==='ops_owner_settings')return {data};if(n==='ops_owner_overview')return {data:overview};if(n==='ops_cashier_invite'){window.invite=a;data.invites=[{id:'inv',branch_id:a.branch,email:a.email}];return {data:code}};if(n==='ops_device_create'){window.device=a;data.devices=[{id:'dev',branch_id:a.branch,label:a.label,paired:false}];return {data:code}};if(n==='ops_revoke'){window.revoke=a;data.devices=[];return {data:null}};if(n==='ops_set_zone'){bs[0].time_zone=a.zone;return {data:null}};throw Error(n)}};
await mountOpsOwner(db,document.querySelector('#root'))();</script></body></html>"""
class Handler(SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path=='/operations-test':
            self.send_response(200);self.send_header('Content-Type','text/html; charset=utf-8');self.end_headers();self.wfile.write(fixture.encode());return
        super().do_GET()
    def log_message(self,*args):pass
server=ThreadingHTTPServer(('127.0.0.1',0),partial(Handler,directory=str(root)))
Thread(target=server.serve_forever,daemon=True).start()
base=f'http://127.0.0.1:{server.server_port}'
mock=common+"""let linked=false;const ad=title=>({source:'direct_trial',creative:{id:'campaign',advertiser:'Test brand',title,message:'Demo'}});
export function createClient(){return {
 auth:{getSession:async()=>({data:{session:{user:{id:'employee',email:'cashier@example.invalid'}}}}),signOut:async()=>({}),onAuthStateChange:()=>{}},
 from:()=>({select:()=>({eq:()=>({maybeSingle:async()=>({data:{id:'employee'}}),single:async()=>({data:{display_name:'Employee',account_type:'cashier'}})})})}),
 rpc:async(n,a)=>{if(n==='is_platform_ad_admin')return {data:false};if(n==='ops_cashier_branches')return {data:linked?bs:[]};if(n==='ops_cashier_join'){window.join=a;linked=true;return {data:null}};if(n==='ops_cashier_data')return {data:cashier};if(n==='ops_device_pair'){window.pair=a;return {data:key}};if(n==='banner_pick')return {data:linked?ad('Cashier banner'):{source:'empty'}};if(n==='ops_device_banner_pick')return {data:a.access_key===key&&!window.revoked?ad('Tablet banner'):{source:'empty'}};if(n==='banner_event'||n==='ops_device_banner_event')return {data:null};if(n==='ops_device_data'){window.access=a;return {data:window.revoked?null:overview}};throw Error(n)}
}}
"""
with sync_playwright() as p:
    browser=p.chromium.launch(**({'executable_path':os.environ['CHROMIUM_PATH']} if os.environ.get('CHROMIUM_PATH') else {}),args=['--no-sandbox'])
    page=browser.new_page(viewport={'width':1024,'height':768})
    errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
    page.route('**/supabase.js',lambda route:route.fulfill(status=200,content_type='application/javascript',body=mock))
    page.goto(base+'/operations-test')
    page.get_by_text('Salon Test · Main').wait_for()
    page.get_by_label('البريد الإلكتروني للموظف').fill('cashier@example.invalid')
    page.get_by_role('button',name='إنشاء رمز الدعوة').click()
    page.get_by_label('رمز دعوة الكاشير').wait_for()
    assert page.get_by_label('رمز دعوة الكاشير').input_value()==code
    page.get_by_label('اسم الجهاز').fill('Tablet')
    page.get_by_role('button',name='إنشاء رابط و QR').click()
    page.get_by_label('QR لربط شاشة الفرع').wait_for()
    link=page.get_by_label('رابط ربط الشاشة').input_value()
    assert '#pair='+code in link
    page.goto(link)
    assert page.get_by_label('رمز الربط').input_value()==code
    assert '#pair=' not in page.url
    assert page.locator('#overviewAdSlot').is_hidden()
    page.get_by_role('button',name='ربط الشاشة').click()
    page.locator('.ops-days').wait_for()
    page.get_by_text('Tablet banner',exact=True).wait_for()
    assert page.evaluate("document.querySelector('.screen-content').getBoundingClientRect().bottom<=document.querySelector('#overviewAdSlot').getBoundingClientRect().top+1")
    assert page.get_by_text('Barber A',exact=True).count()==2
    assert page.get_by_text('متاح للحجز',exact=True).count()>=2
    assert 'Customer one' not in page.locator('body').inner_text()
    assert page.evaluate("window.access.access_key")==key
    assert page.evaluate("document.querySelector('.ops-day').getBoundingClientRect().top===document.querySelector('.ops-day:nth-child(2)').getBoundingClientRect().top")
    page.reload();page.locator('.ops-days').wait_for()
    page.evaluate("window.revoked=true")
    page.get_by_role('button',name='تحديث',exact=True).click()
    page.get_by_text('انتهى ربط الشاشة أو ألغاه صاحب الصالون. اطلب رابطاً جديداً.').wait_for()
    assert page.locator('.ops-days').count()==0
    assert page.locator('#overviewAdSlot').is_hidden()
    page.set_viewport_size({'width':390,'height':844})
    page.goto(base+'/index.html')
    page.get_by_text('لا توجد صلاحية كاشير نشطة. اطلب دعوة من صاحب المحل.').wait_for()
    assert page.locator('nav button:visible').count()==1
    page.locator('#cashier').get_by_label('رمز الدعوة',exact=True).fill(code)
    page.get_by_role('button',name='ربط حساب الكاشير').click()
    page.get_by_text('Customer two',exact=True).wait_for()
    assert page.get_by_text('Customer one',exact=True).is_visible()
    page.get_by_text('Cashier banner',exact=True).wait_for()
    assert page.locator('.ops-total').count()==1
    assert page.evaluate("document.querySelector('.content').getBoundingClientRect().bottom<=document.querySelector('[data-ad-slot=bottom]').getBoundingClientRect().top+1")
    assert page.evaluate('window.join.code')==code
    assert page.evaluate('document.documentElement.scrollWidth<=innerWidth')
    assert not errors,errors
    print('PASS: branch owner invite and QR, one-time pair fragment removed, persistent tablet, revocation hides schedule, cashier-only menu and receipt view, responsive display')
    browser.close()
server.shutdown()
