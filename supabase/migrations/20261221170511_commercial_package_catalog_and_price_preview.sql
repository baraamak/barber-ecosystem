-- Planning and informational catalog only. This migration never enables checkout,
-- creates entitlements, changes gateway configuration or publishes an advertisement.
alter table private.platform_plans add column catalog_visible boolean not null default false,
 add column catalog_description text not null default '' check(length(catalog_description)<=500),
 add column suggested_trial_days int not null default 0 check(suggested_trial_days between 0 and 365);
create table private.pricing_preferences(
 singleton boolean primary key default true check(singleton),
 preview_visible boolean not null default false
);
insert into private.pricing_preferences default values;
create table private.pricing_packages(
 id uuid primary key default gen_random_uuid(),
 kind text not null check(kind in ('salon_ranking','salon_hiring','barber_job','supplier_subscription','salon_banner','barber_banner','supplier_banner')),
 name text not null check(length(btrim(name)) between 2 and 100),
 description text not null default '' check(length(description)<=500),
 currency text not null default 'TRY' check(currency~'^[A-Z]{3}$'),
 price numeric check(price between 0 and 1000000 and price=round(price,2)),
 duration_days int not null check(duration_days between 1 and 365),
 trial_days int not null default 0 check(trial_days between 0 and 365),
 offer_price numeric,
 offer_start date,
 offer_end date,
 visible boolean not null default false,
 updated_at timestamptz not null default now(),
 check(not visible or price is not null),
 check((offer_price is null and offer_start is null and offer_end is null) or
 (price is not null and offer_price is not null and offer_price>=0 and offer_price<price and offer_price=round(offer_price,2) and offer_start is not null and offer_end is not null and offer_start<=offer_end))
);
alter table private.pricing_preferences enable row level security;
alter table private.pricing_packages enable row level security;
revoke all on private.pricing_preferences,private.pricing_packages from public,anon,authenticated;
insert into private.pricing_packages(kind,name,description,duration_days) values
 ('salon_ranking','ظهور الصالون في النتائج الممولة','ظهور ضمن المساحات الثلاث الممولة في نطاق البحث عند توفرها؛ لا يضمن ترتيبًا ثابتًا.',7),
 ('salon_hiring','إعلان توظيف صالون','ترويج إعلان توظيف حسب النطاق الجغرافي المتاح.',7),
 ('barber_job','إعلان حلاق يبحث عن عمل','ترويج الملف الوظيفي حسب نطاق البحث المتاح.',7),
 ('supplier_subscription','اشتراك متجر أدوات الحلاقة','باقة اشتراك شهرية مقترحة لإدارة متجر الأدوات.',30),
 ('salon_banner','إعلان صالون في المساحات الإعلانية','مساحة إعلانية حسب الجمهور والتوافر.',7),
 ('barber_banner','إعلان حلاق في المساحات الإعلانية','ترويج نشاط الحلاق حسب الجمهور والتوافر.',7),
 ('supplier_banner','إعلان منتجات ومتاجر الأدوات','ترويج منتجات المتجر حسب الجمهور والتوافر.',7);

create function private.pricing_manage(action text default 'settings',payload jsonb default '{}'::jsonb) returns jsonb
 language plpgsql security definer set search_path='' as $$
declare result uuid; item uuid; k text; n text; d text; curr text; p numeric; duration int; trial int; op numeric; os date; oe date; vis boolean;
begin
 perform private.platform_require_admin();
 if action='settings' then
  return jsonb_build_object('preview_visible',(select preview_visible from private.pricing_preferences where singleton),
   'gateway_enabled',(select enabled from private.payment_configuration where singleton),
   'plans',coalesce((select jsonb_agg(to_jsonb(x) order by x.name,x.id) from (select id,name,currency,monthly_price,additional_branch,active,catalog_visible,catalog_description,suggested_trial_days from private.platform_plans) x),'[]'::jsonb),
   'packages',coalesce((select jsonb_agg(to_jsonb(x) order by x.kind,x.name,x.id) from private.pricing_packages x),'[]'::jsonb));
 elsif action='set_preview' then
  vis:=(payload->>'visible')::boolean;
  if vis is null then raise exception 'invalid_pricing';end if;
  update private.pricing_preferences set preview_visible=vis where singleton;
  perform private.platform_log('pricing_preview',vis::text);
 elsif action='plan_details' then
  item:=(payload->>'id')::uuid; d:=btrim(coalesce(payload->>'description',''));trial:=(payload->>'trial_days')::int;vis:=(payload->>'visible')::boolean;
  update private.platform_plans set catalog_description=d,suggested_trial_days=trial,catalog_visible=vis where id=item returning id into result;
  if result is null then raise exception 'not_found';end if;
  perform private.platform_log('pricing_plan_details',result::text);
 elsif action='save_package' then
  item:=nullif(payload->>'id','')::uuid;k:=payload->>'kind';n:=btrim(payload->>'name');d:=btrim(coalesce(payload->>'description',''));curr:=upper(btrim(payload->>'currency'));
  p:=nullif(payload->>'price','')::numeric;duration:=(payload->>'duration_days')::int;trial:=(payload->>'trial_days')::int;
  op:=nullif(payload->>'offer_price','')::numeric;os:=nullif(payload->>'offer_start','')::date;oe:=nullif(payload->>'offer_end','')::date;vis:=(payload->>'visible')::boolean;
  if item is null then
   insert into private.pricing_packages(kind,name,description,currency,price,duration_days,trial_days,offer_price,offer_start,offer_end,visible)
   values(k,n,d,curr,p,duration,trial,op,os,oe,vis) returning id into result;
  else
   update private.pricing_packages set kind=k,name=n,description=d,currency=curr,price=p,duration_days=duration,trial_days=trial,offer_price=op,offer_start=os,offer_end=oe,visible=vis,updated_at=now() where id=item returning id into result;
  end if;
  if result is null then raise exception 'not_found';end if;
  perform private.platform_log('pricing_package_save',result::text);
 else raise exception 'invalid_action';end if;
 return jsonb_build_object('id',result);
end $$;
create function public.pricing_manage(action text default 'settings',payload jsonb default '{}'::jsonb) returns jsonb
 language sql security invoker set search_path='' as $$select private.pricing_manage(action,payload)$$;

-- A read-only role-specific preview. No checkout, no order creation, no access changes.
create function private.pricing_catalog() returns jsonb
 language plpgsql stable security definer set search_path='' as $$
declare r text; show_prices boolean;today date:=(now() at time zone 'UTC')::date;
begin
 if auth.uid() is null then raise exception 'not_authorized';end if;
 select account_type::text into r from public.profiles where id=auth.uid();
 if r is null or r not in ('shop_owner','barber','supplier') then raise exception 'not_authorized';end if;
 select preview_visible into show_prices from private.pricing_preferences where singleton;
 return jsonb_build_object('preview_visible',show_prices,
 'plans',case when show_prices and r='shop_owner' then coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'description',p.catalog_description,'currency',p.currency,'monthly_price',p.monthly_price,'additional_branch',p.additional_branch,'trial_days',p.suggested_trial_days) order by p.monthly_price,p.name) from private.platform_plans p where p.active and p.catalog_visible),'[]'::jsonb) else '[]'::jsonb end,
 'packages',case when show_prices then coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'kind',p.kind,'name',p.name,'description',p.description,'currency',p.currency,'price',p.price,'duration_days',p.duration_days,'trial_days',p.trial_days,'offer_price',case when today between p.offer_start and p.offer_end then p.offer_price end,'offer_end',case when today between p.offer_start and p.offer_end then p.offer_end end) order by p.kind,p.price,p.name) from private.pricing_packages p where p.visible and p.price is not null and
 ((r='shop_owner' and p.kind in ('salon_ranking','salon_hiring','salon_banner')) or (r='barber' and p.kind in ('barber_job','barber_banner')) or (r='supplier' and p.kind in ('supplier_subscription','supplier_banner')))),'[]'::jsonb) else '[]'::jsonb end);
end $$;
create function public.pricing_catalog() returns jsonb language sql stable security invoker set search_path='' as $$select private.pricing_catalog()$$;
revoke all on function private.pricing_manage(text,jsonb),public.pricing_manage(text,jsonb),private.pricing_catalog(),public.pricing_catalog() from public,anon,authenticated;
grant execute on function private.pricing_manage(text,jsonb),public.pricing_manage(text,jsonb),private.pricing_catalog(),public.pricing_catalog() to authenticated;
