"""Test new career and course workflows using mocked RPC data, no real writes."""
from pathlib import Path
from http.server import ThreadingHTTPServer,SimpleHTTPRequestHandler
from threading import Thread
from functools import partial
from playwright.sync_api import sync_playwright
import os,base64
root=Path(__file__).resolve().parents[1]/'preview'
fixture='''<!doctype html><html lang="ar" dir="rtl"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><link rel="stylesheet" href="/admin.css"><link rel="stylesheet" href="/hiring.css"><main id="root"></main><script type="module">import {createClient} from '/supabase.js';import {mountHiring} from '/hiring.js';const role=new URLSearchParams(location.search).get('role');await mountHiring(createClient(),document.querySelector('#root'),role)();</script>'''
class Handler(SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith('/career-test'):
            self.send_response(200);self.send_header('Content-Type','text/html; charset=utf-8');self.end_headers();self.wfile.write(fixture.encode());return
        super().do_GET()
    def log_message(self,*args):pass
server=ThreadingHTTPServer(('127.0.0.1',0),partial(Handler,directory=str(root)))
Thread(target=server.serve_forever,daemon=True).start()
mock="""export function createClient(){
const role=new URLSearchParams(location.search).get('role'),loc={country:'Türkiye',province:'Istanbul',city:'Fatih',district:'Aksaray'},candidate={id:'candidate',title:'Experienced barber',description:'Test bio',kind:'candidate',active:true,experience:7,job_type:'full_time',locations:[loc],barber:'Test barber',rating:{total:2,average:4.5}},vacancy={id:'vacancy',kind:'vacancy',title:'Open job',description:'Full time',job_type:'full_time',experience:2,shop:'Test salon',branch:'Main',locations:[loc],location:loc,compensation:{mode:'mixed',min:20000,max:30000,currency:'TRY',period:'month',commission:20}};
let data={posts:role==='barber'?[candidate]:[],branches:role==='shop_owner'?[{id:'branch',name:'Test salon / Main',location:loc}]:[],ads:[],interests:[],policy:{daily_rate:50,currency:'TRY'}},profile=null,photos=[],prefs={enabled:false,locations:[loc],experience:7,job_type:'any',search:''},course={id:'course',title:'Fade class',description:'Practice techniques',shop:'Test salon',branch:'Main',branch_id:'branch',location:loc,starts_at:new Date(Date.now()+86400000).toISOString(),ends_at:new Date(Date.now()+90000000).toISOString(),available:1,seats:1,fee:500,currency:'TRY',active:true,accepted:0},requests=[],courses=[];
return {rpc:async(n,a={})=>{const x=a.payload||{};
if(n==='hiring'){switch(a.action){case 'settings':return {data};case 'locations':return {data:[loc]};case 'search':return {data:[role==='shop_owner'?candidate:vacancy]};case 'save':window.savedPost=x;data.posts=[{...candidate,...x,id:'candidate'}];return {data:{}};}}
if(n==='career'){switch(a.action){case 'profile_get':return {data:{profile,photos}};case 'profile_save':window.savedProfile=x;profile=x;return {data:{}};case 'photo_add':window.savedPhoto=x;photos.push({id:'photo',...x});return {data:{}};case 'candidate_detail':return {data:{profile:{headline:'Hair specialist',skills:'Fade',languages:'Arabic',work_history:'Salon',certificates:'Training',shared:true},photos:[]}};case 'alert_settings':return {data:prefs};case 'alert_save':window.savedPrefs=x;prefs=x;return {data:{}};case 'alert_list':return {data:{unread:prefs.enabled?1:0,matches:prefs.enabled?[{...vacancy,unread:true}]:[]}};case 'course_settings':return {data:{branches:data.branches,courses,requests}};case 'course_search':return {data:[course]};case 'course_apply':window.savedRequest=x;course.request_state='pending';requests=[{...course,id:'req',state:'pending',note:x.note,barber:'Test barber'}];return {data:{}};case 'course_save':window.savedCourse=x;courses=[{...course,...x,id:'course'}];requests=[{...course,id:'req',state:'pending',note:'Interested',barber:'Test barber'}];return {data:{}};case 'course_reply':window.savedReply=x;requests[0].state=x.state;return {data:{}};}}
return {data:[]};
}}}"""
with sync_playwright() as p:
    b=p.chromium.launch(**({'executable_path':os.environ['CHROMIUM_PATH']} if os.environ.get('CHROMIUM_PATH') else {}),args=['--no-sandbox'])
    page=b.new_page(viewport={'width':390,'height':844})
    errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
    page.route('**/supabase.js',lambda r:r.fulfill(content_type='application/javascript',body=mock))
    base=f'http://127.0.0.1:{server.server_port}'
    page.goto(base+'/career-test?role=barber')
    page.get_by_text('Open job',exact=True).wait_for()
    page.locator('[data-tab=profile]').click()
    page.locator('[name=headline]').fill('Hair specialist')
    page.locator('[name=skills]').fill('Fade')
    page.locator('[name=languages]').fill('Arabic, Turkish')
    page.locator('[name=shared]').check()
    page.get_by_role('button',name='حفظ الملف المهني').click()
    page.wait_for_function("window.savedProfile?.skills==='Fade' && window.savedProfile?.shared")
    page.locator('[name=photo]').wait_for()
    # Construct an ordinary PNG using browser canvas, upload through the actual image compressor.
    jpg=page.evaluate("""()=>{const c=document.createElement('canvas');c.width=30;c.height=30;const x=c.getContext('2d');x.fillStyle='#927d55';x.fillRect(0,0,30,30);return c.toDataURL('image/png').split(',')[1]}""")
    page.locator('[name=photo]').set_input_files({'name':'sample.png','mimeType':'image/png','buffer':base64.b64decode(jpg)})
    page.locator('[name=caption]').fill('Sample haircut')
    page.locator('[name=permission]').check()
    page.get_by_role('button',name='رفع الصورة').click()
    page.wait_for_function("window.savedPhoto?.image_data.startsWith('data:image/jpeg;base64,')")
    page.locator('.career-gallery img').wait_for()
    page.locator('[data-tab=posts]').click()
    page.get_by_role('button',name='تعديل',exact=True).click()
    page.locator('[name=compensation_mode]').select_option('mixed')
    page.locator('[name=salary_min]').fill('20000')
    page.locator('[name=salary_max]').fill('30000')
    page.locator('[name=salary_commission]').fill('20')
    page.get_by_role('button',name='حفظ',exact=True).click()
    page.wait_for_function("window.savedPost?.compensation?.mode==='mixed' && window.savedPost?.compensation?.commission===20")
    page.locator('[data-tab=alerts]').click()
    page.locator('[name=enabled]').check()
    page.get_by_role('button',name='حفظ تفضيلات التنبيه').click()
    page.wait_for_function("window.savedPrefs?.enabled && window.savedPrefs?.locations[0]?.city==='Fatih'")
    page.get_by_text('الوظائف المطابقة · 1 جديدة',exact=True).wait_for()
    page.get_by_role('button',name='عرض الفرصة').click()
    page.get_by_text('Open job',exact=True).wait_for()
    page.locator('[data-tab=courses]').click()
    page.get_by_text('Fade class',exact=True).wait_for()
    page.get_by_role('button',name='طلب مقعد').click()
    page.locator('[name=note]').fill('Interested')
    page.get_by_role('button',name='إرسال طلب الالتحاق').click()
    page.wait_for_function("window.savedRequest?.id==='course'")
    assert page.evaluate('document.documentElement.scrollWidth<=innerWidth')
    page.goto(base+'/career-test?role=shop_owner')
    page.get_by_role('button',name='عرض السيرة ومعرض الأعمال').click()
    page.get_by_text('Hair specialist',exact=True).wait_for()
    page.locator('[data-tab=courses]').click()
    page.locator('[name=title]').fill('Modern fades')
    page.locator('[name=description]').fill('Course description')
    start=page.evaluate("""()=>new Date(Date.now()+86400000).toISOString().slice(0,16)""")
    end=page.evaluate("""()=>new Date(Date.now()+90000000).toISOString().slice(0,16)""")
    page.locator('[name=starts_at]').fill(start);page.locator('[name=ends_at]').fill(end)
    page.locator('[name=seats]').fill('1');page.locator('[name=fee]').fill('500')
    page.get_by_role('button',name='حفظ الدورة').click()
    page.wait_for_function("window.savedCourse?.fee===500 && window.savedCourse?.seats===1")
    page.get_by_role('button',name='قبول المقعد').click()
    page.wait_for_function("window.savedReply?.state==='accepted'")
    assert not errors,errors
    print('PASS: career opt-in profile, compressed photo upload, compensation, matching alerts, course application and owner seat approval')
    b.close()
server.shutdown()
