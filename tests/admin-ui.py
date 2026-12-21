from pathlib import Path
from http.server import ThreadingHTTPServer,SimpleHTTPRequestHandler
from threading import Thread
from functools import partial
from playwright.sync_api import sync_playwright
import os
root=Path(__file__).resolve().parents[1]/'preview'
class Handler(SimpleHTTPRequestHandler):
    def log_message(self,*args):pass
server=ThreadingHTTPServer(('127.0.0.1',0),partial(Handler,directory=str(root)))
Thread(target=server.serve_forever,daemon=True).start()
mock="""export function createClient(){let admin=new URLSearchParams(location.search).get('admin')==='1',mfa=false,enrolled=new URLSearchParams(location.search).get('enrolled')==='1';let pricing={preview_visible:false,gateway_enabled:false,plans:[{id:'plan',name:'Salon plan',currency:'TRY',monthly_price:300,additional_branch:100,active:true,catalog_visible:false,suggested_trial_days:0,catalog_description:''}],packages:[{id:'job',kind:'barber_job',name:'Job package',description:'',currency:'TRY',price:null,duration_days:7,trial_days:0,visible:false}]};let data={planned_entity:'individual',entities:[{id:'individual',kind:'individual',legal_name:null,country:'TR',reporting_currency:'TRY',locked:false}],accounts:['google_play','apple_store','galaxy_store','admob','adsense','web_gateway'].map(channel=>({id:'i-'+channel,entity_id:'individual',channel,setup_state:'not_started'})),totals:[],recent:[],orders:[],gateway_enabled:false};return {auth:{getSession:async()=>({data:{session:{user:{email:'test@example.invalid'}}}}),onAuthStateChange:()=>{},signOut:async()=>({}),mfa:{listFactors:async()=>({data:{totp:enrolled?[{id:'factor',status:'verified'}]:[]}}),enroll:async()=>({data:{id:'factor',totp:{qr_code:'data:image/png;base64,',secret:'TEST-ONLY'}}}),challengeAndVerify:async({code})=>{if(code!=='123456')return {error:{message:'bad code'}};mfa=true;enrolled=true;return {data:{}}}}},rpc:async(n,a)=>{if(n==='platform_admin_eligible')return {data:admin};if(n==='is_platform_super_admin')return {data:admin&&mfa};if(!admin)throw Error('unexpected request');if(n==='pricing_manage'){if(!mfa)throw Error('not_authorized');if(a.action==='settings')return {data:pricing};if(a.action==='set_preview'){pricing.preview_visible=a.payload.visible;window.preview=a.payload.visible;return {data:{}}}if(a.action==='save_package'){Object.assign(pricing.packages[0],a.payload);window.savedPackage=a.payload;return {data:{}}}if(a.action==='plan_details'){Object.assign(pricing.plans[0],{catalog_visible:a.payload.visible,suggested_trial_days:a.payload.trial_days,catalog_description:a.payload.description});window.savedPlan=a.payload;return {data:{}}}}if(n==='revenue_manage'){if(!mfa)throw Error('not_authorized');const x=a.payload||{};if(a.action==='settings')return {data};if(a.action==='save_entity'){const id=x.id||'company';if(x.id)Object.assign(data.entities.find(e=>e.id===id),x);else {data.entities.push({...x,id,locked:false});data.accounts.push(...['google_play','apple_store','galaxy_store','admob','adsense','web_gateway'].map(channel=>({id:'c-'+channel,entity_id:id,channel,setup_state:'not_started'})))}return {data:{id}}}if(a.action==='select_entity'){data.planned_entity=x.id;window.planned=x.id;return {data:{}}}if(a.action==='setup_state'){data.accounts.find(c=>c.id===x.id).setup_state=x.state;window.setup=x;return {data:{}}}}if(n==='platform_dashboard')return {data:{accounts:7,verified:4,roles:[{role:'customer',total:3}],daily:[],shop_receipts:[],generated_at:'2026-12-21T00:00Z'}};if(n==='platform_list')return {data:a.kind==='users'?[{id:'1',display_name:'Test account',email:'test@example.invalid',role:'customer',verified:true,review:'clear',note:''}]:[]};if(n==='platform_review'){window.saved=a;return {data:null}};if(n==='banner_settings')return {data:{policies:[{audience:'cashier',mode:'direct',daily_rate:50,currency:'TRY'},{audience:'tablet',mode:'direct',daily_rate:75,currency:'TRY'}],campaigns:[]}};throw Error(n)}}}"""
with sync_playwright() as p:
    b=p.chromium.launch(**({'executable_path':os.environ['CHROMIUM_PATH']} if os.environ.get('CHROMIUM_PATH') else {}),args=['--no-sandbox'])
    page=b.new_page(viewport={'width':1280,'height':800})
    errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
    page.route('**/supabase.js',lambda r:r.fulfill(content_type='application/javascript',body=mock))
    url=f'http://127.0.0.1:{server.server_port}/admin.html'
    page.goto(url);page.get_by_text('هذا الحساب ليس ضمن الإدارة العليا المعتمدة.').wait_for();assert page.locator('#workspace').is_hidden()
    page.goto(url+'?admin=1');page.get_by_role('button',name='إعداد تطبيق المصادقة').click();assert page.locator('#workspace').is_hidden()
    page.locator('#mfaForm input').fill('111111');page.locator('#mfaForm button').click();page.get_by_text('تعذر التحقق.',exact=False).wait_for()
    page.locator('#mfaForm input').fill('123456');page.locator('#mfaForm button').click()
    page.get_by_text('كل الحسابات',exact=True).wait_for();assert page.locator('.metric').first.locator('strong').inner_text()=='7'
    page.get_by_role('button',name='المستخدمون',exact=True).click();page.get_by_text('Test account').wait_for()
    page.get_by_role('button',name='حالة المراجعة').click();page.locator('#editor select').select_option('review');page.locator('#editor textarea').fill('check');page.locator('#editor').get_by_role('button',name='حفظ').click();page.wait_for_function("window.saved?.state==='review'")
    page.get_by_role('button',name='الإعلانات والمساحات',exact=True).click();page.wait_for_function("document.querySelector('#bannerPolicyForm select').options.length===2")
    page.locator('#bannerPolicyForm select[name=audience]').select_option('tablet');assert page.locator('#bannerPolicyForm input[name=daily_rate]').input_value()=='75'
    page.get_by_role('button',name='الأرباح والتحصيل',exact=True).click()
    page.get_by_role('heading',name='Google AdMob',exact=True).wait_for()
    assert page.get_by_text('غير متصل',exact=True).count()==6
    assert page.get_by_text('بوابة الويب معطّلة — لا يُحصّل المال.').is_visible()
    page.get_by_label('إعداد Google Play Billing').select_option('ready_for_review')
    page.locator('.revenue-channel').filter(has_text='Google Play Billing').get_by_role('button',name='حفظ مرحلة الإعداد').click()
    page.wait_for_function("window.setup?.state==='ready_for_review'")
    page.get_by_role('button',name='إضافة ملف شركة / فرد').click()
    page.get_by_label('الاسم القانوني (يمكن استكماله لاحقًا)').fill('Future Company')
    page.get_by_role('button',name='حفظ الملف').click()
    page.get_by_role('button',name='اعتماد هذا الملف للتخطيط').wait_for()
    page.once('dialog',lambda d:d.accept())
    page.get_by_role('button',name='اعتماد هذا الملف للتخطيط').click()
    page.wait_for_function("window.planned==='company'")
    page.get_by_text('المستفيد المخطط: Future Company · شركة',exact=True).wait_for()
    assert page.get_by_text('غير متصل',exact=True).count()==6
    page.get_by_role('button',name='الباقات والأسعار',exact=True).click()
    page.get_by_text('الكتالوج مغلق · إطلاق تجريبي',exact=True).wait_for()
    page.get_by_role('button',name='تعديل الباقة',exact=True).click()
    page.get_by_label('السعر العادي (فارغ للمسودة؛ صفر للمجاني)').fill('150')
    page.get_by_label('سعر العرض (اختياري)').fill('99')
    page.get_by_label('بداية العرض (UTC)').fill('2026-12-21')
    page.get_by_label('نهاية العرض (UTC)').fill('2026-12-31')
    page.get_by_label('إظهار الباقة في المعاينة عند فتح الكتالوج').check()
    page.locator('.pricing-form').get_by_role('button',name='حفظ',exact=True).click()
    page.wait_for_function("window.savedPackage?.price==='150' && window.savedPackage?.offer_price==='99'")
    page.get_by_role('button',name='إعداد العرض والتجربة',exact=True).click()
    page.get_by_label('أيام التجربة المقترحة (لا تُفعّل تلقائياً)').fill('30')
    page.get_by_label('إظهار الخطة في المعاينة إذا كانت متاحة').check()
    page.locator('.pricing-form').get_by_role('button',name='حفظ',exact=True).click()
    page.wait_for_function("window.savedPlan?.trial_days==='30'")
    page.once('dialog',lambda d:d.accept());page.get_by_role('button',name='إظهار معاينة الأسعار',exact=True).click()
    page.get_by_text('معاينة الأسعار مفتوحة',exact=True).wait_for()
    page.set_viewport_size({'width':390,'height':844});assert page.evaluate('document.documentElement.scrollWidth<=innerWidth')
    page.get_by_role('button',name='تسجيل الخروج').click();assert page.locator('#workspace').is_hidden()
    page.goto(url+'?admin=1&enrolled=1');page.locator('#mfaForm').wait_for();assert page.locator('#mfaSetup').is_hidden();assert page.locator('#workspace').is_hidden();page.locator('#mfaForm input').fill('123456');page.locator('#mfaForm button').click();page.locator('#workspace').wait_for();assert page.locator('#mfaSecret').inner_text()==''
    assert not errors,errors
    print('PASS: admin authorization, real dashboard values, review action, operational advertising policies, responsive and logout')
    b.close()
server.shutdown()
