import {createClient} from './supabase.js';
import {mountBanner,clearBanner} from './commerce.js?v=018';
import {uuid} from './salon-shared.js?v=018';
import {opsRpc,renderOverview} from './branch-operations.js?v=018';
const db=createClient('https://lhgkplxlupbmlmuaqykt.supabase.co','sb_publishable_xOhFBYhtDb48uyxH9YmoCQ_ZdX71t_m',{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false,storageKey:'barber-display-guest'}});
const $=id=>document.getElementById(id),root=$('screenOverview'),status=$('screenStatus'),pair=$('screenPair'),code=$('screenCode'),form=$('screenPairForm'),refresh=$('screenRefresh'),disconnect=$('screenDisconnect');
const banner=$('overviewAdSlot');const hideBanner=()=>{clearBanner(banner);banner.hidden=true;};
const keyName='barber.overview.device.v1';let access=null,busy=false,generation=0;const fragment=new URLSearchParams(location.hash.slice(1)),requested=uuid(fragment.get('pair'));
if(location.hash)history.replaceState(null,'',location.pathname+location.search);
try{access=uuid(localStorage.getItem(keyName))}catch{}
function show(){pair.hidden=!!access;refresh.hidden=disconnect.hidden=!access;}
function clear(message){generation++;access=null;try{localStorage.removeItem(keyName)}catch{}root.replaceChildren();hideBanner();show();status.textContent=message;}
async function load(){
 if(!access||busy)return;const n=++generation,key=access;busy=true;refresh.disabled=true;
 try{const d=await opsRpc(db,'ops_device_data',{access_key:key});if(n!==generation)return;if(!d){clear('انتهى ربط الشاشة أو ألغاه صاحب الصالون. اطلب رابطاً جديداً.');return}renderOverview(root,d);banner.hidden=false;void mountBanner(db,banner,{accessKey:key});status.textContent='متصل · تحديث تلقائي كل 30 ثانية';}
 catch{if(n===generation){root.replaceChildren();hideBanner();status.textContent='تعذر الاتصال. أُخفي الجدول حتى يعود الاتصال ببيانات حديثة.';}}
 finally{busy=false;refresh.disabled=false;}
}
form.onsubmit=async e=>{e.preventDefault();if(busy)return;const token=uuid(code.value.trim());if(!token){status.textContent='رمز الربط غير صحيح.';return}busy=true;const b=form.querySelector('button');b.disabled=true;try{const key=await opsRpc(db,'ops_device_pair',{code:token});if(!uuid(key))throw Error();access=key;try{localStorage.setItem(keyName,key)}catch{status.textContent='تم الربط لهذه الجلسة فقط. التخزين غير متاح.'}code.value='';show();}catch{status.textContent='تعذر الربط. الرمز منتهٍ أو مستخدم أو غير صالح.';}finally{busy=false;b.disabled=false}if(access)void load()};
refresh.onclick=()=>void load();disconnect.onclick=()=>{if(confirm('فصل الشاشة من هذا الجهاز؟ يمكنك طلب رابط جديد.'))clear('تم فصل الشاشة محلياً. يمكن للمالك إلغاء صلاحيتها من الإدارة.');};
$('screenFullscreen').onclick=async()=>{try{if(document.fullscreenElement)await document.exitFullscreen();else if(document.documentElement.requestFullscreen)await document.documentElement.requestFullscreen();else status.textContent='استخدم وضع ملء الشاشة أو أضف الصفحة إلى الشاشة الرئيسية من متصفح الجهاز.';}catch{status.textContent='ملء الشاشة غير متاح في هذا المتصفح.'}};
if(requested){clear('رابط جديد جاهز للربط.');code.value=requested;}show();if(access)void load();
setInterval(()=>{if(!document.hidden)void load()},30000);document.addEventListener('visibilitychange',()=>{if(!document.hidden)void load()});window.addEventListener('online',()=>void load());window.addEventListener('offline',()=>{root.replaceChildren();hideBanner();status.textContent='لا يوجد اتصال بالإنترنت. الجدول مخفي.';});
