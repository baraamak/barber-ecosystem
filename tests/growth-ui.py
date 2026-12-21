"""Browser test of growth user/admin modules and signup; mocked only, no real emails."""
from pathlib import Path
from http.server import ThreadingHTTPServer,SimpleHTTPRequestHandler
from threading import Thread
from functools import partial
from playwright.sync_api import sync_playwright
import os
root=Path(__file__).resolve().parents[1]/'preview'
code='11111111-2222-4333-8444-555555555555'
user_fixture="""<!doctype html><html lang=ar dir=rtl><link rel=stylesheet href=/growth.css><body><div id=root></div><script type=module>
import {mountGrowthUser} from '/growth.js';
let d={eligible:true,accepting:true,early_enabled:true,early:false,code:null,joined:1,confirmed:1,approved:0,location:null};
const db={rpc:async(n,a)=>{if(n!=='growth_my')throw Error(n);if(a.action==='generate')d.code='CODE';if(a.action==='location'){window.locationSaved=a.payload;d.location=a.payload;}return {data:d}}};await mountGrowthUser(db,document.querySelector('#root'))();</script></body></html>""".replace('CODE',code)
admin_fixture="""<!doctype html><html lang=ar dir=rtl><link rel=stylesheet href=/admin.css><link rel=stylesheet href=/growth.css><body><div id=root></div><script type=module>
import {mountGrowthAdmin} from '/growth.js';
let d={accepting:true,early_enabled:false,codes:2,joined:1,confirmed:1,approved:0,early:0,located:2};
let referral={invited_id:'x',invited_name:'Invited',inviter_name:'Inviter',invited_role:'supplier',verified:true,inviter_verified:true,activity:true,state:'pending',country:'Türkiye',city:'Istanbul'};
let person={user_id:'x',display_name:'Invited',role:'supplier',activity:true,early:false,country:'Türkiye',city:'Istanbul'};
const db={rpc:async(n,a)=>{if(n!=='growth_admin')throw Error(n);if(a.action==='settings')return {data:d};if(a.action==='referrals')return {data:[referral]};if(a.action==='candidates')return {data:[person]};if(a.action==='cities')return {data:[{country:'Türkiye',city:'Istanbul',accounts:2,customers:1,barbers:0,owners:0,suppliers:1,new_30d:1,referred:1,approved:d.approved,branches:3}]};if(a.action==='configure')Object.assign(d,a.payload);if(a.action==='review'){referral.state=a.payload.state;d.approved=1}if(a.action==='recognition'){person.early=a.payload.grant;d.early=1}return {data:{saved:true}}}};await mountGrowthAdmin(db,document.querySelector('#root'));</script></body></html>"""
class Handler(SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path in ('/growth-user','/growth-admin'):
            self.send_response(200);self.send_header('Content-Type','text/html; charset=utf-8');self.end_headers();self.wfile.write((user_fixture if self.path=='/growth-user' else admin_fixture).encode());return
        super().do_GET()
    def log_message(self,*args): pass
server=ThreadingHTTPServer(('127.0.0.1',0),partial(Handler,directory=str(root)))
Thread(target=server.serve_forever,daemon=True).start()
with sync_playwright() as p:
    b=p.chromium.launch(**({'executable_path':os.environ['CHROMIUM_PATH']} if os.environ.get('CHROMIUM_PATH') else {}),args=['--no-sandbox'])
    page=b.new_page(viewport={'width':390,'height':844})
    errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
    url=f'http://127.0.0.1:{server.server_port}'
    page.goto(url+'/growth-user')
    page.get_by_role('button',name='إنشاء رابط الدعوة').click()
    page.get_by_label('رابط الدعوة الشخصي').wait_for()
    assert ('ref='+code) in page.get_by_label('رابط الدعوة الشخصي').input_value()
    assert page.locator('.growth-qr canvas').is_visible()
    page.get_by_label('الدولة',exact=True).fill('Türkiye')
    page.get_by_label('المدينة',exact=True).fill('Istanbul')
    page.get_by_role('button',name='حفظ المدينة').click()
    page.wait_for_function("window.locationSaved?.city==='Istanbul'")
    page.get_by_text('تم الحفظ.',exact=True).wait_for()
    page.get_by_role('button',name='حذف المدينة').click()
    page.wait_for_function("window.locationSaved?.city===''")
    page.goto(url+'/growth-admin')
    page.get_by_role('button',name='اعتماد الدعوة',exact=True).wait_for()
    page.once('dialog',lambda d:d.accept());page.get_by_role('button',name='اعتماد الدعوة',exact=True).click()
    page.get_by_text('دعوة معتمدة',exact=True).wait_for()
    page.get_by_label('السماح بمنح شارة المشارك المبكر').check()
    page.get_by_role('button',name='حفظ إعدادات الاستقطاب').click()
    page.get_by_text('تم الحفظ.',exact=True).wait_for()
    page.get_by_role('button',name='المشاركون الأوائل',exact=True).click()
    page.once('dialog',lambda d:d.accept());page.get_by_role('button',name='منح الشارة',exact=True).click()
    page.get_by_role('button',name='إلغاء الشارة',exact=True).wait_for()
    page.get_by_role('button',name='نمو المدن',exact=True).click()
    page.get_by_text('Türkiye · Istanbul',exact=True).wait_for()
    assert page.get_by_role('cell',name='3',exact=True).count()==1
    assert page.evaluate('document.documentElement.scrollWidth<=innerWidth')
    mock="""export function createClient(){return {auth:{getSession:async()=>({data:{session:null}}),onAuthStateChange:()=>{},signUp:async(a)=>{window.sent=a;return {data:{},error:null}}}}}"""
    page.route('**/supabase.js',lambda r:r.fulfill(content_type='application/javascript',body=mock))
    page.goto(url+'/auth.html?ref='+code)
    page.locator('#referralHint').wait_for()
    assert page.locator('#newFields').is_visible()
    page.locator('#name').fill('Invited')
    page.locator('#accountType').select_option('supplier')
    page.locator('#email').fill('invite@example.invalid')
    page.locator('#password').fill('mock-password')
    page.locator('#submit').click()
    page.wait_for_function("window.sent?.options?.data?.referral_code==="+repr(code))
    assert page.evaluate("window.sent.options.data.account_type")=='supplier'
    assert not errors,errors
    print('PASS growth invitation QR, optional city, referral review, early recognition, city counts, signup attribution')
    b.close()
server.shutdown()
