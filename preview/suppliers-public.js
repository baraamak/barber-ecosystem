import {createClient} from './supabase.js';
import {uuid} from './salon-shared.js?v=022';
import {mountSupplierMarket,mountBanner} from './commerce.js?v=022';
const db=createClient('https://lhgkplxlupbmlmuaqykt.supabase.co','sb_publishable_xOhFBYhtDb48uyxH9YmoCQ_ZdX71t_m',{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false,storageKey:'barber-public-guest'}});
const query=new URL(location.href).searchParams,root=document.querySelector('#supplierMarket'),store=uuid(query.get('store'));
if(query.has('store')&&!store)root.textContent='رابط المتجر غير صالح.';
else void mountSupplierMarket(db,root,store)();
void mountBanner(db,document.querySelector('[data-ad-slot="bottom"]'));
