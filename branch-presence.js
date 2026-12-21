import {el,receptionStates} from './salon-shared.js?v=021';
export function mountPresenceOwner(db,root){
 const form=root.querySelector('form'),branch=form.elements.branch,state=form.elements.state,note=form.elements.note,wait=form.elements.wait,valid=form.elements.valid,lat=form.elements.latitude,lon=form.elements.longitude,save=form.querySelector('[type=submit]'),status=root.querySelector('[role=status]'),locationButton=root.querySelector('#branchLocation'),clear=root.querySelector('#branchClearLocation'),waitLabel=wait.closest('label');
 let rows=[],busy=false,loading=false,locating=false;
 function reflect(){waitLabel.hidden=state.value!=='wait';wait.disabled=busy||loading||state.value!=='wait';note.disabled=busy||loading||state.value==='unknown';}
 function show(){
  const b=rows.find(x=>x.id===branch.value);
  state.value=b?.state||'unknown';note.value=b?.note||'';wait.value=b?.wait_minutes??'';valid.value='240';lat.value=b?.latitude??'';lon.value=b?.longitude??'';
  for(const e of form.elements)e.disabled=!b||busy||loading;
  branch.disabled=busy||loading||!rows.length;locationButton.disabled=!b||busy||loading||locating;clear.disabled=!b||busy||loading;save.disabled=!b||loading||busy;reflect();
 }
 async function refresh(){
  if(loading)return;loading=true;save.disabled=true;const old=branch.value;status.textContent='جارٍ تحميل الفروع…';
  try{const {data,error}=await db.rpc('branch_presence_settings');if(error)throw error;rows=data||[];branch.replaceChildren(...rows.map(b=>new Option(b.shop+' / '+b.branch,b.id)));if(rows.some(b=>b.id===old))branch.value=old;if(!rows.length)branch.append(new Option('أنشئ فرعاً أولاً',''));status.textContent=rows.length?'':'لا يوجد فرع نشط بعد.'}
  catch{rows=[];branch.replaceChildren(new Option('تعذر تحميل الفروع',''));status.textContent='تعذر تحميل إعدادات الاستقبال.'}
  finally{loading=false;show()}
 }
 state.replaceChildren(...Object.entries(receptionStates).map(([value,label])=>new Option(label,value)));branch.onchange=show;state.onchange=reflect;
 locationButton.onclick=()=>{
  if(locating||!navigator.geolocation){status.textContent='أدخل إحداثيات الفرع يدوياً إذا لم يتوفر تحديد الموقع.';return}
  const id=branch.value;locating=true;locationButton.disabled=true;status.textContent='تأكد أنك موجود داخل الفرع الآن. جارٍ تحديد الموقع…';
  navigator.geolocation.getCurrentPosition(p=>{locating=false;locationButton.disabled=false;if(id!==branch.value)return;lat.value=p.coords.latitude.toFixed(6);lon.value=p.coords.longitude.toFixed(6);status.textContent='تم تحديد الموقع. اضغط حفظ لتثبيته.'},()=>{locating=false;locationButton.disabled=false;status.textContent='تعذر تحديد الموقع. أدخل الإحداثيات يدوياً.'},{enableHighAccuracy:true,timeout:15000,maximumAge:0});
 };
 clear.onclick=()=>{lat.value=lon.value='';status.textContent='سيزال الموقع عند الحفظ.'};
 form.onsubmit=async e=>{
  e.preventDefault();if(busy||loading||!rows.some(b=>b.id===branch.value))return;
  const latitude=lat.value.trim()===''?null:Number(lat.value),longitude=lon.value.trim()===''?null:Number(lon.value);
  if((latitude===null)!==(longitude===null)||latitude!==null&&(!Number.isFinite(latitude)||!Number.isFinite(longitude)||Math.abs(latitude)>90||Math.abs(longitude)>180)){status.textContent='أدخل إحداثيات صحيحة أو اترك الحقلين فارغين.';return}
  const params={branch:branch.value,state:state.value,note:state.value==='unknown'?'':note.value.trim(),wait_minutes:state.value==='wait'&&wait.value!==''?Number(wait.value):null,valid_minutes:Number(valid.value),latitude,longitude};
  busy=true;save.disabled=branch.disabled=locationButton.disabled=clear.disabled=true;status.textContent='جارٍ الحفظ…';
  try{const {error}=await db.rpc('branch_presence_save',params);if(error)throw error;await refresh();status.textContent='تم حفظ حالة الفرع وموقعه.'}
  catch{status.textContent='تعذر الحفظ. تحقق من البيانات والصلاحيات.'}
  finally{busy=false;const hasBranch=rows.some(b=>b.id===branch.value);for(const e of form.elements)e.disabled=!hasBranch;branch.disabled=!rows.length;locationButton.disabled=!hasBranch||locating;clear.disabled=save.disabled=!hasBranch;reflect();}
 };
 return refresh;
}
