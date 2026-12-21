-- Private inventory. Public RPCs intentionally expose only published catalog items and eligible trial banners.
create function private.safe_web_url(value text) returns boolean language sql immutable set search_path='' as $$
 select value is null or (char_length(value)<=600 and value ~ '^https://[A-Za-z0-9][A-Za-z0-9.-]*(:[0-9]{1,5})?([/?#][^[:space:][:cntrl:]]*)?$' and strpos(value,chr(92))=0)
$$;
create function private.safe_jpeg(value text) returns boolean language plpgsql immutable set search_path='' as $$
declare raw bytea;
begin
 if value is null then return true;end if;
 if char_length(value)>105000 or value !~ '^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$' then return false;end if;
 raw:=decode(substr(value,24),'base64');
 return octet_length(raw)>4 and substring(raw from 1 for 3)=decode('ffd8ff','hex') and substring(raw from octet_length(raw)-1 for 2)=decode('ffd9','hex');
exception when others then return false;
end $$;
create table private.supplier_stores (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null unique references auth.users(id) on delete cascade,
 name text not null check(char_length(name) between 2 and 100), city text not null check(char_length(city)<=100),
 description text not null default '' check(char_length(description)<=600),
 website text check(private.safe_web_url(website)), published boolean not null default false
);
create table private.supplier_products (
 id uuid primary key default gen_random_uuid(), store_id uuid not null references private.supplier_stores(id) on delete cascade,
 name text not null check(char_length(name) between 2 and 120), category text not null check(category in ('tools','care','furniture','consumables','other')),
 description text not null default '' check(char_length(description)<=400),
 price numeric check(price is null or (price between 0.01 and 10000000 and price=round(price,2))),
 currency text not null check(currency ~ '^[A-Z]{3}$'), image_data text check(private.safe_jpeg(image_data)),
 published boolean not null default true, updated_at timestamptz not null default now()
);
create index supplier_products_store on private.supplier_products(store_id,updated_at);
alter table private.supplier_stores enable row level security;
alter table private.supplier_products enable row level security;
revoke all on private.supplier_stores,private.supplier_products from public,anon,authenticated;

create function private.supplier_settings()
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('store',to_jsonb(s)-'owner_id',
 'products',coalesce((select jsonb_agg(to_jsonb(p) order by p.updated_at desc,p.id) from (select * from private.supplier_products p where p.store_id=s.id order by updated_at desc,id limit 100) p),'[]'::jsonb))
 from private.supplier_stores s where s.owner_id=auth.uid() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.account_type::text='supplier')
$$;
create function private.supplier_save(name text,city text,description text,website text,published boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); result uuid;
begin
 if not exists(select 1 from public.profiles p where p.id=actor and p.account_type::text='supplier') then raise exception 'not_authorized';end if;
 insert into private.supplier_stores(owner_id,name,city,description,website,published)
 values(actor,btrim(name),btrim(coalesce(city,'')),btrim(coalesce(description,'')),nullif(btrim(website),''),coalesce(published,false))
 on conflict(owner_id) do update set name=excluded.name,city=excluded.city,description=excluded.description,website=excluded.website,published=excluded.published
 returning id into result;
 return result;
end $$;
create function private.supplier_product_save(product uuid,name text,category text,description text,price numeric,currency text,image_data text,published boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare store uuid; result uuid;
begin
 select s.id into store from private.supplier_stores s where s.owner_id=auth.uid() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.account_type::text='supplier') for update;
 if not found then raise exception 'not_authorized';end if;
 if product is null then
 if (select count(*) from private.supplier_products p where p.store_id=store)>=100 then raise exception 'product_limit';end if;
 insert into private.supplier_products(store_id,name,category,description,price,currency,image_data,published)
 values(store,btrim(name),category,btrim(coalesce(description,'')),price,upper(btrim(currency)),image_data,coalesce(published,false)) returning id into result;
 else
 update private.supplier_products p set name=btrim(supplier_product_save.name),category=supplier_product_save.category,description=btrim(coalesce(supplier_product_save.description,'')),price=supplier_product_save.price,currency=upper(btrim(supplier_product_save.currency)),image_data=supplier_product_save.image_data,published=coalesce(supplier_product_save.published,false),updated_at=now() where p.id=product and p.store_id=store returning id into result;
 if not found then raise exception 'not_authorized';end if;
 end if;
 return result;
end $$;
create function private.supplier_market(search text default '',store uuid default null,page_offset int default 0)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('store',(select to_jsonb(s)-'owner_id' from private.supplier_stores s where s.id=store and s.published),
 'products',coalesce((select jsonb_agg(to_jsonb(q) order by q.name,q.id) from (
 select p.id,p.name,p.category,p.description,p.price,p.currency,p.image_data,s.id store_id,s.name store_name,s.city,s.website
 from private.supplier_products p join private.supplier_stores s on s.id=p.store_id
 where p.published and s.published and (store is null or s.id=store)
 and (coalesce(trim(search),'')='' or strpos(lower(concat_ws(' ',p.name,p.category,p.description,s.name,s.city)),lower(left(trim(search),120)))>0)
 order by p.name,p.id limit 20 offset greatest(coalesce(page_offset,0),0)) q),'[]'::jsonb))
$$;

-- The authority to set prices and enable advertising does not depend on a self-selected account type.
create table private.platform_ad_admins (user_id uuid primary key references auth.users(id) on delete cascade);
create table private.banner_policies (
 audience text primary key check(audience in ('guest','customer','barber','shop_owner','supplier')),
 mode text not null check(mode in ('direct','google_fallback','google_only','off')),
 daily_rate numeric check(daily_rate is null or (daily_rate between 0.01 and 1000000 and daily_rate=round(daily_rate,2))),
 currency text not null check(currency ~ '^[A-Z]{3}$')
);
insert into private.banner_policies(audience,mode,currency) select a,'direct','TRY' from unnest(array['guest','customer','barber','shop_owner','supplier']) a;
create table private.banner_campaigns (
 id uuid primary key default gen_random_uuid(), applicant uuid references auth.users(id) on delete cascade,
 advertiser text not null check(char_length(advertiser) between 2 and 100),
 title text not null check(char_length(title) between 2 and 80), message text not null default '' check(char_length(message)<=120),
 target_url text check(private.safe_web_url(target_url)), image_data text check(private.safe_jpeg(image_data)),
 audience text not null references private.banner_policies(audience),
 days int not null check(days in (1,7,30)),
 quoted_total numeric check(quoted_total is null or quoted_total>0), currency text not null,
 status text not null check(status in ('awaiting_payment','active_trial','stopped','cancelled')),
 created_at timestamptz not null default now(), starts_at timestamptz, ends_at timestamptz
);
create index banner_campaigns_audience on private.banner_campaigns(audience,status,ends_at);
create index banner_campaigns_applicant on private.banner_campaigns(applicant,created_at);
create table private.banner_events (
 campaign_id uuid not null references private.banner_campaigns(id) on delete cascade,
 day date not null, viewer_hash bytea not null, clicked boolean not null default false,
 primary key(campaign_id,day,viewer_hash)
);
alter table private.platform_ad_admins enable row level security;
alter table private.banner_policies enable row level security;
alter table private.banner_campaigns enable row level security;
alter table private.banner_events enable row level security;
revoke all on private.platform_ad_admins,private.banner_policies,private.banner_campaigns,private.banner_events from public,anon,authenticated;
create function private.is_platform_ad_admin() returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from private.platform_ad_admins a where a.user_id=auth.uid())
$$;
create function private.banner_audience() returns text language sql stable security definer set search_path='' as $$
 select case when auth.uid() is null then 'guest' else (select p.account_type::text from public.profiles p where p.id=auth.uid()) end
$$;
create function private.banner_can_apply() returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and (private.is_platform_ad_admin() or private.banner_audience() in ('supplier','shop_owner'))
$$;
create function private.banner_settings()
returns jsonb language sql stable security definer set search_path='' as $$
 select case when not coalesce(private.banner_can_apply(),false) then null else jsonb_build_object(
 'admin',private.is_platform_ad_admin(),
 'policies',(select jsonb_agg(to_jsonb(p) order by p.audience) from private.banner_policies p),
 'campaigns',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id) from (
 select a.id,a.advertiser,a.title,a.message,a.target_url,a.image_data,a.audience,a.days,a.quoted_total,a.currency,a.created_at,a.starts_at,a.ends_at,
 case when a.status='active_trial' and a.ends_at<=now() then 'expired' else a.status end status,
 (select count(*) from private.banner_events e where e.campaign_id=a.id) impressions,
 (select count(*) from private.banner_events e where e.campaign_id=a.id and e.clicked) clicks
 from private.banner_campaigns a where a.applicant=auth.uid() or private.is_platform_ad_admin()
 order by a.created_at desc,a.id limit 50) q),'[]'::jsonb)) end
$$;
create function private.banner_policy_save(audience text,mode text,daily_rate numeric,currency text)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not private.is_platform_ad_admin() then raise exception 'not_authorized';end if;
 update private.banner_policies p set mode=banner_policy_save.mode,daily_rate=banner_policy_save.daily_rate,currency=upper(btrim(banner_policy_save.currency)) where p.audience=banner_policy_save.audience;
 if not found then raise exception 'invalid_audience';end if;
end $$;
create function private.banner_request(advertiser text,title text,message text,target_url text,image_data text,audience text,days int,expected_total numeric,currency text)
returns uuid language plpgsql security definer set search_path='' as $$
declare p private.banner_policies%rowtype; result uuid; actor uuid:=auth.uid(); amount numeric;
begin
 if not coalesce(private.banner_can_apply(),false) then raise exception 'not_authorized';end if;
 perform 1 from public.profiles where id=actor for update;
 if not found then raise exception 'not_authorized';end if;
 if days is null or days not in (1,7,30) then raise exception 'invalid_duration';end if;
 select * into p from private.banner_policies bp where bp.audience=banner_request.audience for share;
 if not found or p.mode not in ('direct','google_fallback') then raise exception 'slot_unavailable';end if;
 amount:=p.daily_rate*days;
 if amount is distinct from expected_total or p.currency is distinct from currency then raise exception 'price_changed';end if;
 if (select count(*) from private.banner_campaigns a where a.applicant=actor and a.status='awaiting_payment')>=10 then raise exception 'request_limit';end if;
 insert into private.banner_campaigns(applicant,advertiser,title,message,target_url,image_data,audience,days,quoted_total,currency,status)
 values(actor,btrim(advertiser),btrim(title),btrim(coalesce(message,'')),nullif(btrim(target_url),''),image_data,audience,days,amount,p.currency,'awaiting_payment') returning id into result;
 return result;
end $$;
-- No payment provider exists in beta. Only the platform owner can run an explicitly marked unpaid trial.
-- Future payment webhook must verify the provider receipt on the server; never expose paid activation to clients.
create function private.banner_activate_trial(campaign uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not private.is_platform_ad_admin() then raise exception 'not_authorized';end if;
 update private.banner_campaigns a set status='active_trial',starts_at=now(),ends_at=now()+make_interval(hours=>24*a.days)
 from private.banner_policies p where a.id=campaign and a.status='awaiting_payment' and p.audience=a.audience and p.mode in ('direct','google_fallback');
 if not found then raise exception 'campaign_not_ready';end if;
end $$;
create function private.banner_stop(campaign uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
 update private.banner_campaigns a set status=case when a.status='awaiting_payment' then 'cancelled' else 'stopped' end
 where a.id=campaign and (a.applicant=auth.uid() or private.is_platform_ad_admin()) and a.status in ('awaiting_payment','active_trial');
 if not found then raise exception 'not_authorized';end if;
end $$;
create function private.banner_pick(viewer uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 with policy as (select * from private.banner_policies p where p.audience=private.banner_audience()),
 chosen as (select a.id,a.advertiser,a.title,a.message,a.target_url,a.image_data from private.banner_campaigns a join policy p on p.audience=a.audience
 where p.mode in ('direct','google_fallback') and a.status='active_trial' and a.starts_at<=now() and a.ends_at>now() and viewer is not null
 order by md5(a.id::text||viewer::text||date_trunc('hour',now())::text),a.id limit 1)
 select coalesce((select jsonb_build_object('source','direct_trial','creative',to_jsonb(c)) from chosen c),
 (select jsonb_build_object('source',case when p.mode in ('google_fallback','google_only') then 'google_pending' else 'empty' end) from policy p),jsonb_build_object('source','empty'))
$$;
create function private.banner_event(campaign uuid,viewer uuid,clicked boolean default false)
returns void language plpgsql security definer set search_path='' as $$
declare day_utc date:=(now() at time zone 'UTC')::date; digest bytea;
begin
 if campaign is null or viewer is null then return;end if;
 digest:=sha256(convert_to(campaign::text||day_utc::text||viewer::text,'UTF8'));
 if not exists(select 1 from private.banner_campaigns a join private.banner_policies p on p.audience=a.audience where a.id=campaign and a.audience=private.banner_audience() and p.mode in ('direct','google_fallback') and a.status='active_trial' and a.starts_at<=now() and a.ends_at>now()) then return;end if;
 if coalesce(clicked,false) then update private.banner_events e set clicked=true where e.campaign_id=campaign and e.day=day_utc and e.viewer_hash=digest;
 else insert into private.banner_events(campaign_id,day,viewer_hash) values(campaign,day_utc,digest) on conflict do nothing;end if;
end $$;

-- Expose only invoker wrappers. Helper functions remain private and ungranted.
create function public.supplier_settings() returns jsonb language sql stable security invoker set search_path='' as $$select private.supplier_settings()$$;
create function public.supplier_save(name text,city text,description text,website text,published boolean) returns uuid language sql security invoker set search_path='' as $$select private.supplier_save(name,city,description,website,published)$$;
create function public.supplier_product_save(product uuid,name text,category text,description text,price numeric,currency text,image_data text,published boolean) returns uuid language sql security invoker set search_path='' as $$select private.supplier_product_save(product,name,category,description,price,currency,image_data,published)$$;
create function public.supplier_market(search text default '',store uuid default null,page_offset int default 0) returns jsonb language sql stable security invoker set search_path='' as $$select private.supplier_market(search,store,page_offset)$$;
create function public.is_platform_ad_admin() returns boolean language sql stable security invoker set search_path='' as $$select private.is_platform_ad_admin()$$;
create function public.banner_settings() returns jsonb language sql stable security invoker set search_path='' as $$select private.banner_settings()$$;
create function public.banner_policy_save(audience text,mode text,daily_rate numeric,currency text) returns void language sql security invoker set search_path='' as $$select private.banner_policy_save(audience,mode,daily_rate,currency)$$;
create function public.banner_request(advertiser text,title text,message text,target_url text,image_data text,audience text,days int,expected_total numeric,currency text) returns uuid language sql security invoker set search_path='' as $$select private.banner_request(advertiser,title,message,target_url,image_data,audience,days,expected_total,currency)$$;
create function public.banner_activate_trial(campaign uuid) returns void language sql security invoker set search_path='' as $$select private.banner_activate_trial(campaign)$$;
create function public.banner_stop(campaign uuid) returns void language sql security invoker set search_path='' as $$select private.banner_stop(campaign)$$;
create function public.banner_pick(viewer uuid) returns jsonb language sql stable security invoker set search_path='' as $$select private.banner_pick(viewer)$$;
create function public.banner_event(campaign uuid,viewer uuid,clicked boolean default false) returns void language sql security invoker set search_path='' as $$select private.banner_event(campaign,viewer,clicked)$$;

revoke all on function private.safe_web_url(text),private.safe_jpeg(text),private.banner_audience(),private.banner_can_apply() from public,anon,authenticated;
revoke all on function private.supplier_settings(),private.supplier_save(text,text,text,text,boolean),private.supplier_product_save(uuid,text,text,text,numeric,text,text,boolean),private.is_platform_ad_admin(),private.banner_settings(),private.banner_policy_save(text,text,numeric,text),private.banner_request(text,text,text,text,text,text,int,numeric,text),private.banner_activate_trial(uuid),private.banner_stop(uuid),public.supplier_settings(),public.supplier_save(text,text,text,text,boolean),public.supplier_product_save(uuid,text,text,text,numeric,text,text,boolean),public.is_platform_ad_admin(),public.banner_settings(),public.banner_policy_save(text,text,numeric,text),public.banner_request(text,text,text,text,text,text,int,numeric,text),public.banner_activate_trial(uuid),public.banner_stop(uuid) from public,anon,authenticated;
grant execute on function private.supplier_settings(),private.supplier_save(text,text,text,text,boolean),private.supplier_product_save(uuid,text,text,text,numeric,text,text,boolean),private.is_platform_ad_admin(),private.banner_settings(),private.banner_policy_save(text,text,numeric,text),private.banner_request(text,text,text,text,text,text,int,numeric,text),private.banner_activate_trial(uuid),private.banner_stop(uuid),public.supplier_settings(),public.supplier_save(text,text,text,text,boolean),public.supplier_product_save(uuid,text,text,text,numeric,text,text,boolean),public.is_platform_ad_admin(),public.banner_settings(),public.banner_policy_save(text,text,numeric,text),public.banner_request(text,text,text,text,text,text,int,numeric,text),public.banner_activate_trial(uuid),public.banner_stop(uuid) to authenticated;
revoke all on function private.supplier_market(text,uuid,int),private.banner_pick(uuid),private.banner_event(uuid,uuid,boolean),public.supplier_market(text,uuid,int),public.banner_pick(uuid),public.banner_event(uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function private.supplier_market(text,uuid,int),private.banner_pick(uuid),private.banner_event(uuid,uuid,boolean),public.supplier_market(text,uuid,int),public.banner_pick(uuid),public.banner_event(uuid,uuid,boolean) to anon,authenticated;
