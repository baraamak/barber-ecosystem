"""Browser regression for real markup with mocked Supabase, no real accounts or payments."""
from pathlib import Path
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from threading import Thread
from functools import partial
from playwright.sync_api import sync_playwright
import os,re
root=Path(__file__).resolve().parents[1]/'preview'
markup=(root/'index.html').read_text()
sections=''.join(re.search(r'<section id="'+sid+r'".*?</section>',markup,re.S).group(0).replace('class="page"','class="page active"') for sid in ('supplier','bannerConsole'))
fixture='''<!doctype html><html lang=ar dir=rtl><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1"><link rel=stylesheet href=/theme.css><link rel=stylesheet href=/salon.css><body><main>'''+sections+'''</main><script type=module>
import {mountSupplierOwner,mountBannerConsole} from '/commerce.js';
const policy={audience:'customer',mode:'direct',daily_rate:100,currency:'TRY'};
const data={store:null,products:[]},ads={policies:[policy],campaigns:[]};
const db={rpc:async(n,a)=>{if(n==='supplier_settings')return {data};if(n==='supplier_save'){data.store={id:'8be10000-0000-4000-8000-000000000001',...a};return {data:data.store.id}};if(n==='supplier_product_save'){window.productSaved=a;data.products=[{id:'item',...a}];return {data:'item'}};if(n==='banner_settings')return {data:ads};if(n==='banner_request'){window.bannerSaved=a;ads.campaigns=[{id:'ad',status:'awaiting_payment',quoted_total:a.expected_total,...a}];return {data:'ad'}};if(n==='banner_activate_trial'){ads.campaigns[0].status='active_trial';return {data:null}};if(n==='banner_policy_save'){Object.assign(policy,a);return {data:null}};throw Error(n)}};
await mountSupplierOwner(db,document.querySelector('#supplier'))();
await mountBannerConsole(db,document.querySelector('#bannerConsole'),location.search.includes('admin'))();
</script></body></html>'''
class Handler(SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith('/commerce-test'):
            self.send_response(200);self.send_header('Content-Type','text/html; charset=utf-8');self.end_headers();self.wfile.write(fixture.encode());return
        super().do_GET()
    def log_message(self,*args):pass
server=ThreadingHTTPServer(('127.0.0.1',0),partial(Handler,directory=str(root)))
Thread(target=server.serve_forever,daemon=True).start()
base=f'http://127.0.0.1:{server.server_port}'
mock='''export function createClient(){return {rpc:async(n,a)=>{if(n==='supplier_market'){window.searchArgs=a;return {data:{products:[{id:'item',store_id:'8be10000-0000-4000-8000-000000000001',name:'Test clipper',category:'tools',description:'Model',price:1200,currency:'TRY',store_name:'Test supplier',city:'Istanbul',website:'https://example.invalid'}]}}}if(n==='banner_pick')return {data:location.search.includes('google')?{source:'google_pending'}:{source:'direct_trial',creative:{id:'ad',advertiser:'Test supplier',title:'Test ad',message:'Test offer',target_url:'https://example.invalid'}}};if(n==='banner_event'){window.impression=a;return {data:null}};throw Error(n)}}}'''
with sync_playwright() as p:
    browser=p.chromium.launch(**({'executable_path':os.environ['CHROMIUM_PATH']} if os.environ.get('CHROMIUM_PATH') else {}),args=['--no-sandbox'])
    page=browser.new_page(viewport={'width':390,'height':844})
    errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
    page.route('**/supabase.js',lambda route:route.fulfill(status=200,content_type='application/javascript',body=mock))
    page.goto(base+'/commerce-test')
    sf=page.locator('#supplierStoreForm')
    sf.locator('[name=name]').fill('Test supplier');sf.locator('[name=published]').check();sf.locator('[type=submit]').click()
    page.get_by_text('تم حفظ المتجر.',exact=True).wait_for()
    pf=page.locator('#supplierProductForm')
    pf.locator('[name=name]').fill('Test clipper');pf.locator('[name=price]').fill('1200');pf.locator('[type=submit]').click()
    page.get_by_text('تم حفظ المنتج.',exact=True).wait_for();assert page.evaluate('window.productSaved.price')==1200
    assert page.locator('#supplierProductList').get_by_text('Test clipper').is_visible()
    assert not page.locator('#bannerPolicyCard').is_visible()
    def request():
        f=page.locator('#bannerRequestForm')
        f.locator('[name=advertiser]').fill('Test supplier');f.locator('[name=title]').fill('Test ad')
        f.locator('[name=days]').select_option('7');f.locator('[type=submit]').click()
        page.get_by_text('تم حفظ الطلب بانتظار الدفع. لن يُنشر تلقائياً في النسخة التجريبية.').wait_for()
        assert page.evaluate('window.bannerSaved.expected_total')==700
    request();assert page.get_by_role('button',name='تفعيل تجريبي دون دفع').count()==0
    page.goto(base+'/commerce-test?admin')
    page.locator('#bannerPolicyCard').wait_for();request()
    page.on('dialog',lambda d:d.accept())
    page.get_by_role('button',name='تفعيل تجريبي دون دفع').click()
    page.get_by_text('تم تفعيل إعلان تجريبي.').wait_for()
    page.goto(base+'/suppliers.html')
    page.get_by_text('Test clipper',exact=True).wait_for()
    page.locator('.banner-panel').wait_for()
    assert page.locator('.banner-panel').get_by_text('Test ad',exact=True).is_visible()
    assert page.locator('.banner-panel').get_by_text('إعلان تجريبي · Test supplier').is_visible()
    assert page.evaluate("document.querySelector('.salon-shell').getBoundingClientRect().bottom<=document.querySelector('.ad-reserve').getBoundingClientRect().top+1")
    assert page.evaluate("document.documentElement.scrollWidth<=innerWidth")
    page.wait_for_function('window.impression?.clicked===false')
    page.goto(base+'/suppliers.html?google')
    page.wait_for_function("document.querySelector('.ad-reserve').dataset.source==='google_pending'")
    assert page.locator('.banner-panel').count()==0
    assert not errors,errors
    print('PASS: supplier store/product forms, server quote display, unpaid request, admin-only trial, public catalog, mobile banner layout and Google pending')
    browser.close()
server.shutdown()
