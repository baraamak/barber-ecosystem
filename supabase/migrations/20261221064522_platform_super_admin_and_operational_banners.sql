-- Super admin authority is a private, explicit allowlist; never a self-selected profile role.
create table private.platform_super_admins(
 user_id uuid primary key references auth.users(id) on delete cascade,
 granted_at timestamptz not null default now()
);
alter table private.platform_super_admins enable row level security;
revoke all on private.platform_super_admins from public,anon,authenticated;
create function private.is_platform_super_admin() returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from private.platform_super_admins a join auth.users u on u.id=a.user_id where a.user_id=auth.uid() and u.email_confirmed_at is not null)
$$;
create function public.is_platform_super_admin() returns boolean language sql stable security invoker set search_path='' as $$select private.is_platform_super_admin()$$;
revoke all on function private.is_platform_super_admin(),public.is_platform_super_admin() from public,anon,authenticated;
grant execute on function private.is_platform_super_admin(),public.is_platform_super_admin() to authenticated;
create or replace function private.is_platform_ad_admin() returns boolean language sql stable security definer set search_path='' as $$
 select private.is_platform_super_admin() or (auth.uid() is not null and exists(select 1 from private.platform_ad_admins a where a.user_id=auth.uid()))
$$;

-- Separate operational inventory. Existing prices and modes remain unchanged.
alter table private.banner_policies drop constraint banner_policies_audience_check;
alter table private.banner_policies add constraint banner_policies_audience_check check(audience in ('guest','customer','barber','shop_owner','supplier','cashier','tablet'));
insert into private.banner_policies(audience,mode,currency) values('cashier','direct','TRY'),('tablet','direct','TRY') on conflict(audience) do nothing;
create or replace function private.banner_audience() returns text language sql stable security definer set search_path='' as $$
 select case when auth.uid() is null then 'guest' else (select case when p.account_type='cashier' and not exists(select 1 from private.branch_cashiers c join public.branches b on b.id=c.branch_id where c.user_id=p.id and c.revoked_at is null and b.is_active) then null else p.account_type::text end from public.profiles p where p.id=auth.uid()) end
$$;
create function private.banner_pick_for(audience text,viewer uuid) returns jsonb language sql stable security definer set search_path='' as $$
 with policy as (select * from private.banner_policies p where p.audience=banner_pick_for.audience),
 chosen as (select a.id,a.advertiser,a.title,a.message,a.target_url,a.image_data from private.banner_campaigns a join policy p on p.audience=a.audience
 where p.mode in ('direct','google_fallback') and a.status='active_trial' and a.starts_at<=now() and a.ends_at>now() and viewer is not null
 order by md5(a.id::text||viewer::text||date_trunc('hour',now())::text),a.id limit 1)
 select coalesce((select jsonb_build_object('source','direct_trial','creative',to_jsonb(c)) from chosen c),
 (select jsonb_build_object('source',case when p.mode in ('google_fallback','google_only') then 'google_pending' else 'empty' end) from policy p),jsonb_build_object('source','empty'))
$$;
create function private.banner_record_for(audience text,campaign uuid,viewer uuid,clicked boolean) returns void language plpgsql security definer set search_path='' as $$
declare day_utc date:=(now() at time zone 'UTC')::date; digest bytea;
begin
 if campaign is null or viewer is null then return;end if;
 digest:=sha256(convert_to(campaign::text||day_utc::text||viewer::text,'UTF8'));
 if not exists(select 1 from private.banner_campaigns a join private.banner_policies p on p.audience=a.audience where a.id=campaign and a.audience=banner_record_for.audience and p.mode in ('direct','google_fallback') and a.status='active_trial' and a.starts_at<=now() and a.ends_at>now()) then return;end if;
 if coalesce(clicked,false) then update private.banner_events e set clicked=true where e.campaign_id=campaign and e.day=day_utc and e.viewer_hash=digest;
 else insert into private.banner_events(campaign_id,day,viewer_hash) values(campaign,day_utc,digest) on conflict do nothing;end if;
end $$;
create or replace function private.banner_pick(viewer uuid) returns jsonb language sql stable security definer set search_path='' as $$select private.banner_pick_for(private.banner_audience(),viewer)$$;
create or replace function private.banner_event(campaign uuid,viewer uuid,clicked boolean default false) returns void language sql security definer set search_path='' as $$select private.banner_record_for(private.banner_audience(),campaign,viewer,clicked)$$;
-- A tablet key is verified on each request. It does not reveal the branch or confer any user privilege.
create function private.ops_banner_device(access_key uuid) returns uuid language sql stable security definer set search_path='' as $$
 select d.id from private.branch_display_devices d join public.branches b on b.id=d.branch_id
 where d.access_hash=private.ops_hash(access_key) and d.revoked_at is null and d.paired_at is not null and d.access_expires>now() and b.is_active
$$;
create function private.ops_device_banner_pick(access_key uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select case when private.ops_banner_device(access_key) is null then jsonb_build_object('source','empty') else private.banner_pick_for('tablet',private.ops_banner_device(access_key)) end
$$;
create function private.ops_device_banner_event(access_key uuid,campaign uuid,clicked boolean default false) returns void language sql security definer set search_path='' as $$
 select private.banner_record_for('tablet',campaign,private.ops_banner_device(access_key),clicked)
$$;
create function public.ops_device_banner_pick(access_key uuid) returns jsonb language sql stable security invoker set search_path='' as $$select private.ops_device_banner_pick(access_key)$$;
create function public.ops_device_banner_event(access_key uuid,campaign uuid,clicked boolean default false) returns void language sql security invoker set search_path='' as $$select private.ops_device_banner_event(access_key,campaign,clicked)$$;
revoke all on function private.banner_pick_for(text,uuid),private.banner_record_for(text,uuid,uuid,boolean),private.ops_banner_device(uuid) from public,anon,authenticated;
revoke all on function private.ops_device_banner_pick(uuid),private.ops_device_banner_event(uuid,uuid,boolean),public.ops_device_banner_pick(uuid),public.ops_device_banner_event(uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function private.ops_device_banner_pick(uuid),private.ops_device_banner_event(uuid,uuid,boolean),public.ops_device_banner_pick(uuid),public.ops_device_banner_event(uuid,uuid,boolean) to anon,authenticated;

-- Administrative records and audit trail. Review flags are NOT account bans; trials are NOT payments.
create table private.platform_user_reviews(user_id uuid primary key references auth.users(id) on delete cascade,state text not null check(state in ('clear','review')),note text not null default '' check(length(note)<=500),updated_at timestamptz not null default now());
create table private.platform_content_holds(kind text not null check(kind in ('shop','store','product')),target uuid not null,created_at timestamptz not null default now(),primary key(kind,target));
create table private.platform_plans(id uuid primary key default gen_random_uuid(),name text not null check(length(name) between 2 and 100),currency text not null check(currency~'^[A-Z]{3}$'),monthly_price numeric not null check(monthly_price between 0 and 1000000 and monthly_price=round(monthly_price,2)),additional_branch numeric not null check(additional_branch between 0 and 1000000 and additional_branch=round(additional_branch,2)),active boolean not null default true,updated_at timestamptz not null default now());
create table private.platform_trials(organization_id uuid primary key references public.organizations(id) on delete cascade,plan_id uuid not null references private.platform_plans(id),starts_at timestamptz not null,ends_at timestamptz not null,stopped_at timestamptz,check(ends_at>starts_at));
create table private.platform_markets(id uuid primary key default gen_random_uuid(),country text not null check(length(country) between 2 and 100),city text not null check(length(city) between 2 and 100),stage text not null check(stage in ('planned','pilot','live','paused')),updated_at timestamptz not null default now());
create unique index platform_markets_unique on private.platform_markets(lower(country),lower(city));
create table private.platform_audit(id bigint generated always as identity primary key,actor uuid references auth.users(id) on delete set null,action text not null,target text not null,created_at timestamptz not null default now());
alter table private.platform_user_reviews enable row level security;
alter table private.platform_content_holds enable row level security;
alter table private.platform_plans enable row level security;
alter table private.platform_trials enable row level security;
alter table private.platform_markets enable row level security;
alter table private.platform_audit enable row level security;
revoke all on private.platform_user_reviews,private.platform_content_holds,private.platform_plans,private.platform_trials,private.platform_markets,private.platform_audit from public,anon,authenticated;
create function private.platform_require_admin() returns void language plpgsql stable security definer set search_path='' as $$
begin if not private.is_platform_super_admin() then raise exception 'not_authorized';end if;end $$;
create function private.platform_log(action text,target text) returns void language sql security definer set search_path='' as $$
 insert into private.platform_audit(actor,action,target) values(auth.uid(),action,target)
$$;
create function private.platform_dashboard() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare data jsonb;
begin
 perform private.platform_require_admin();
 select jsonb_build_object(
 'accounts',(select count(*) from auth.users),
 'verified',(select count(*) from auth.users u where u.email_confirmed_at is not null),
 'roles',coalesce((select jsonb_agg(to_jsonb(q) order by q.role) from (select p.account_type::text role,count(*) total from public.profiles p group by p.account_type) q),'[]'::jsonb),
 'organizations',(select count(*) from public.organizations),
 'shops',(select count(*) from public.shops),
 'active_branches',(select count(*) from public.branches b where b.is_active),
 'stores',(select count(*) from private.supplier_stores),
 'products',(select count(*) from private.supplier_products),
 'appointments',(select count(*) from public.appointments),
 'appointments_30d',(select count(*) from public.appointments a where a.created_at>=now()-interval '30 days'),
 'customers_30d',(select count(*) from auth.users u where u.created_at>=now()-interval '30 days'),
 'active_banners',(select count(*) from private.banner_campaigns a where a.status='active_trial' and a.ends_at>now()),
 'pending_banners',(select count(*) from private.banner_campaigns a where a.status='awaiting_payment'),
 'active_local_ads',(select count(*) from private.local_ads a where a.stopped_at is null and a.ends_at>now()),
 'active_trials',(select count(*) from private.platform_trials t where t.stopped_at is null and t.ends_at>now()),
 'countries',(select count(distinct nullif(btrim(b.country),'')) from public.branches b where b.is_active),
 'cashiers',(select count(*) from private.branch_cashiers c where c.revoked_at is null),
 'tablets',(select count(*) from private.branch_display_devices d where d.paired_at is not null and d.revoked_at is null and d.access_expires>now()),
 'shop_receipts',coalesce((select jsonb_agg(to_jsonb(q) order by q.currency) from (
 select r.currency,count(*) receipts,sum(r.gross) gross,sum(r.discount) discount,sum(r.paid) paid from private.checkout_receipts r where r.completed_at>=now()-interval '30 days' group by r.currency) q),'[]'::jsonb),
 'daily',coalesce((select jsonb_agg(jsonb_build_object('day',d.day::date,'accounts',(select count(*) from auth.users u where u.created_at>=d.day and u.created_at<d.day+interval '1 day'),'appointments',(select count(*) from public.appointments a where a.created_at>=d.day and a.created_at<d.day+interval '1 day')) order by d.day) from generate_series(date_trunc('day',now())-interval '13 days',date_trunc('day',now()),interval '1 day') d(day)),'[]'::jsonb),
 'generated_at',now()) into data;
 return data;
end $$;
create function private.platform_list(kind text,search text default '',page_offset int default 0) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare term text:=lower(left(btrim(coalesce(search,'')),120)); off int:=greatest(coalesce(page_offset,0),0); result jsonb;
begin
 perform private.platform_require_admin();
 if kind='users' then
 select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id),'[]'::jsonb) into result from (
 select u.id,u.email,u.email_confirmed_at is not null verified,u.created_at,p.display_name,p.account_type::text role,coalesce(r.state,'clear') review,coalesce(r.note,'') note,
 exists(select 1 from private.platform_super_admins a where a.user_id=u.id) super_admin
 from auth.users u left join public.profiles p on p.id=u.id left join private.platform_user_reviews r on r.user_id=u.id
 where strpos(lower(concat_ws(' ',u.email,p.display_name,p.account_type::text)),term)>0 or term='' order by u.created_at desc,u.id limit 30 offset off) q;
 elsif kind='organizations' then
 select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id),'[]'::jsonb) into result from (
 select o.id,o.name,o.created_at,u.email owner_email,(select count(*) from public.shops s where s.organization_id=o.id) shops,
 (select count(*) from public.shops s join public.branches b on b.shop_id=s.id where s.organization_id=o.id) branches,
 t.plan_id,p.name plan_name,t.ends_at,case when t.organization_id is null then 'unassigned' when t.stopped_at is not null then 'ended' when t.ends_at<=now() then 'expired' else 'trial' end subscription
 from public.organizations o left join auth.users u on u.id=o.created_by left join private.platform_trials t on t.organization_id=o.id left join private.platform_plans p on p.id=t.plan_id
 where term='' or strpos(lower(concat_ws(' ',o.name,u.email)),term)>0 order by o.created_at desc,o.id limit 30 offset off) q;
 elsif kind='shops' then
 select coalesce(jsonb_agg(to_jsonb(q) order by q.name,q.id),'[]'::jsonb) into result from (
 select s.id,s.name,o.name organization,s.public_listing,s.public_page_enabled,(select count(*) from public.branches b where b.shop_id=s.id) branches,
 exists(select 1 from private.platform_content_holds h where h.kind='shop' and h.target=s.id) held
 from public.shops s join public.organizations o on o.id=s.organization_id where term='' or strpos(lower(concat_ws(' ',s.name,o.name)),term)>0 order by s.name,s.id limit 30 offset off) q;
 elsif kind='branches' then
 select coalesce(jsonb_agg(to_jsonb(q) order by q.name,q.id),'[]'::jsonb) into result from (
 select b.id,b.name,s.name shop,b.city,b.country,b.is_active,(select count(*) from public.branch_barbers bb where bb.branch_id=b.id and bb.is_active) barbers
 from public.branches b join public.shops s on s.id=b.shop_id where term='' or strpos(lower(concat_ws(' ',b.name,s.name,b.city,b.country)),term)>0 order by b.name,b.id limit 30 offset off) q;
 elsif kind='stores' then
 select coalesce(jsonb_agg(to_jsonb(q) order by q.name,q.id),'[]'::jsonb) into result from (
 select s.id,s.name,s.city,s.published,(select count(*) from private.supplier_products p where p.store_id=s.id) products,
 exists(select 1 from private.platform_content_holds h where h.kind='store' and h.target=s.id) held
 from private.supplier_stores s where term='' or strpos(lower(concat_ws(' ',s.name,s.city)),term)>0 order by s.name,s.id limit 30 offset off) q;
 elsif kind='products' then
 select coalesce(jsonb_agg(to_jsonb(q) order by q.name,q.id),'[]'::jsonb) into result from (
 select p.id,p.name,s.name store,p.price,p.currency,p.published,exists(select 1 from private.platform_content_holds h where h.kind='product' and h.target=p.id) held
 from private.supplier_products p join private.supplier_stores s on s.id=p.store_id where term='' or strpos(lower(concat_ws(' ',p.name,s.name)),term)>0 order by p.name,p.id limit 30 offset off) q;
 elsif kind='plans' then
 select coalesce(jsonb_agg(to_jsonb(q) order by q.name,q.id),'[]'::jsonb) into result from (select p.* from private.platform_plans p where term='' or strpos(lower(p.name),term)>0 order by p.name,p.id limit 30 offset off) q;
 elsif kind='markets' then
 with locations as (select lower(btrim(b.country)) country_key,lower(btrim(b.city)) city_key,min(btrim(b.country)) country,min(btrim(b.city)) city,count(*) branches,count(*) filter(where b.is_active) active_branches
 from public.branches b where nullif(btrim(b.country),'') is not null and nullif(btrim(b.city),'') is not null group by 1,2)
 select coalesce(jsonb_agg(to_jsonb(q) order by q.country,q.city),'[]'::jsonb) into result from (
 select m.id,coalesce(m.country,l.country) country,coalesce(m.city,l.city) city,coalesce(m.stage,'unconfigured') stage,coalesce(l.branches,0) branches,coalesce(l.active_branches,0) active_branches
 from private.platform_markets m full join locations l on lower(m.country)=l.country_key and lower(m.city)=l.city_key
 where term='' or strpos(lower(concat_ws(' ',coalesce(m.country,l.country),coalesce(m.city,l.city))),term)>0 order by country,city limit 30 offset off) q;
 elsif kind='campaigns' then
 select coalesce(jsonb_agg(to_jsonb(q) order by q.starts_at desc,q.id),'[]'::jsonb) into result from (
 select * from (select a.id,'local'::text kind,a.kind subtype,s.name shop,b.name branch,a.starts_at,a.ends_at,a.stopped_at from private.local_ads a join public.branches b on b.id=a.branch_id join public.shops s on s.id=b.shop_id
 union all select a.id,'offer',a.kind,s.name,b.name,a.starts_at,a.ends_at,a.stopped_at from private.booking_offers a join public.branches b on b.id=a.branch_id join public.shops s on s.id=b.shop_id) c
 where term='' or strpos(lower(concat_ws(' ',c.shop,c.branch,c.subtype)),term)>0 order by c.starts_at desc,c.id limit 30 offset off) q;
 elsif kind='banners' then
 select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id),'[]'::jsonb) into result from (
 select a.id,a.title,a.advertiser,a.audience,a.quoted_total,a.currency,case when a.status='active_trial' and a.ends_at<=now() then 'expired' else a.status end status,a.created_at,a.ends_at,
 (select count(*) from private.banner_events e where e.campaign_id=a.id) impressions,(select count(*) from private.banner_events e where e.campaign_id=a.id and e.clicked) clicks
 from private.banner_campaigns a where term='' or strpos(lower(concat_ws(' ',a.title,a.advertiser,a.audience)),term)>0 order by a.created_at desc,a.id limit 30 offset off) q;
 elsif kind='audit' then
 select coalesce(jsonb_agg(to_jsonb(q) order by q.id desc),'[]'::jsonb) into result from (select a.id,a.action,a.target,a.created_at,u.email actor from private.platform_audit a left join auth.users u on u.id=a.actor where term='' or strpos(lower(concat_ws(' ',a.action,a.target)),term)>0 order by a.id desc limit 30 offset off) q;
 else raise exception 'invalid_kind';end if;
 return result;
end $$;
create function private.platform_review(user_id uuid,state text,note text) returns void language plpgsql security definer set search_path='' as $$
begin perform private.platform_require_admin();
 if not exists(select 1 from auth.users u where u.id=platform_review.user_id) then raise exception 'not_found';end if;
 insert into private.platform_user_reviews(user_id,state,note) values(user_id,state,btrim(coalesce(note,''))) on conflict on constraint platform_user_reviews_pkey do update set state=excluded.state,note=excluded.note,updated_at=now();
 perform private.platform_log('user_review_'||state,user_id::text);
end $$;
-- On hold the content cannot be republished by its owner. Release leaves it unpublished.
create function private.platform_content_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare k text:=TG_ARGV[0]; publish boolean;
begin
 if k='shop' then publish:=(to_jsonb(NEW)->>'public_listing')::boolean or (to_jsonb(NEW)->>'public_page_enabled')::boolean;
 else publish:=(to_jsonb(NEW)->>'published')::boolean;end if;
 if publish and exists(select 1 from private.platform_content_holds h where h.kind=k and h.target=NEW.id) then raise exception 'platform_content_held';end if;
 return NEW;
end $$;
create trigger platform_shop_hold_guard before update of public_listing,public_page_enabled on public.shops for each row execute function private.platform_content_guard('shop');
create trigger platform_store_hold_guard before update of published on private.supplier_stores for each row execute function private.platform_content_guard('store');
create trigger platform_product_hold_guard before update of published on private.supplier_products for each row execute function private.platform_content_guard('product');
create function private.platform_hold(kind text,target uuid,held boolean) returns void language plpgsql security definer set search_path='' as $$
begin perform private.platform_require_admin();
 if held is null then raise exception 'invalid_state';end if;
 -- Lock content first to serialize the hold against attempts to publish.
 if kind='shop' then perform 1 from public.shops s where s.id=target for update;
 elsif kind='store' then perform 1 from private.supplier_stores s where s.id=target for update;
 elsif kind='product' then perform 1 from private.supplier_products p where p.id=target for update;
 else raise exception 'invalid_kind';end if;
 if not found then raise exception 'not_found';end if;
 if held then
 insert into private.platform_content_holds(kind,target) values(kind,target) on conflict on constraint platform_content_holds_pkey do nothing;
 if kind='shop' then update public.shops s set public_listing=false,public_page_enabled=false where s.id=target;
 elsif kind='store' then update private.supplier_stores s set published=false where s.id=target;
 else update private.supplier_products p set published=false where p.id=target;end if;
 else delete from private.platform_content_holds h where h.kind=platform_hold.kind and h.target=platform_hold.target;end if;
 perform private.platform_log(kind||case when held then '_hold' else '_release' end,target::text);
end $$;
create function private.platform_plan_save(plan uuid,name text,currency text,monthly_price numeric,additional_branch numeric,active boolean) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid;
begin perform private.platform_require_admin();
 if plan is null then insert into private.platform_plans(name,currency,monthly_price,additional_branch,active) values(btrim(name),upper(btrim(currency)),monthly_price,additional_branch,active) returning id into result;
 else update private.platform_plans p set name=btrim(platform_plan_save.name),currency=upper(btrim(platform_plan_save.currency)),monthly_price=platform_plan_save.monthly_price,additional_branch=platform_plan_save.additional_branch,active=platform_plan_save.active,updated_at=now() where p.id=plan returning id into result;end if;
 if result is null then raise exception 'not_found';end if;perform private.platform_log('plan_save',result::text);return result;
end $$;
create function private.platform_trial_save(organization uuid,plan uuid,days int,stop boolean default false) returns void language plpgsql security definer set search_path='' as $$
begin perform private.platform_require_admin();
 if stop then update private.platform_trials t set stopped_at=now() where t.organization_id=organization and t.stopped_at is null;if not found then raise exception 'not_found';end if;
 else
 if days is null or days not between 1 and 365 or not exists(select 1 from private.platform_plans p where p.id=plan and p.active) then raise exception 'invalid_trial';end if;
 insert into private.platform_trials(organization_id,plan_id,starts_at,ends_at) values(organization,plan,now(),now()+make_interval(days=>days))
 on conflict(organization_id) do update set plan_id=excluded.plan_id,starts_at=excluded.starts_at,ends_at=excluded.ends_at,stopped_at=null;
 end if;
 perform private.platform_log(case when stop then 'trial_stop' else 'trial_start' end,organization::text);
end $$;
create function private.platform_market_save(country text,city text,stage text) returns void language plpgsql security definer set search_path='' as $$
#variable_conflict use_column
declare result uuid;
begin perform private.platform_require_admin();
 insert into private.platform_markets(country,city,stage) values(btrim(platform_market_save.country),btrim(platform_market_save.city),platform_market_save.stage)
 on conflict(lower(country),lower(city)) do update set stage=excluded.stage,updated_at=now() returning id into result;
 perform private.platform_log('market_stage',result::text);
end $$;
create function private.platform_stop_campaign(kind text,campaign uuid) returns void language plpgsql security definer set search_path='' as $$
begin perform private.platform_require_admin();
 if kind='local' then update private.local_ads a set stopped_at=now() where a.id=campaign and a.stopped_at is null and a.ends_at>now();
 elsif kind='offer' then update private.booking_offers a set stopped_at=now() where a.id=campaign and a.stopped_at is null and a.ends_at>now();
 else raise exception 'invalid_kind';end if;
 if not found then raise exception 'not_found';end if;perform private.platform_log(kind||'_stop',campaign::text);
end $$;
create function private.platform_banner_audit() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if private.is_platform_super_admin() then
 if TG_TABLE_NAME='banner_policies' then perform private.platform_log('banner_policy_save',NEW.audience);
 else perform private.platform_log('banner_'||NEW.status,NEW.id::text);end if;
 end if;return NEW;
end $$;
create trigger platform_banner_policy_audit after update on private.banner_policies for each row execute function private.platform_banner_audit();
create trigger platform_banner_campaign_audit after insert or update of status on private.banner_campaigns for each row execute function private.platform_banner_audit();

-- Owner can see assigned trial and current plan reference; no payment or enforcement is simulated.
create function private.platform_org_billing() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('organization',o.name,'plan',p.name,'currency',p.currency,'monthly_price',p.monthly_price,'additional_branch',p.additional_branch,'ends_at',t.ends_at,
 'status',case when t.organization_id is null then 'unassigned' when t.stopped_at is not null then 'ended' when t.ends_at<=now() then 'expired' else 'trial' end) order by o.name),'[]'::jsonb)
 from public.organizations o join public.organization_members m on m.organization_id=o.id left join private.platform_trials t on t.organization_id=o.id left join private.platform_plans p on p.id=t.plan_id
 where m.user_id=auth.uid() and m.role in ('owner','co_owner','organization_admin','billing_manager')
$$;
create function public.platform_dashboard() returns jsonb language sql stable security invoker set search_path='' as $$select private.platform_dashboard()$$;
create function public.platform_list(kind text,search text default '',page_offset int default 0) returns jsonb language sql stable security invoker set search_path='' as $$select private.platform_list(kind,search,page_offset)$$;
create function public.platform_review(user_id uuid,state text,note text) returns void language sql security invoker set search_path='' as $$select private.platform_review(user_id,state,note)$$;
create function public.platform_hold(kind text,target uuid,held boolean) returns void language sql security invoker set search_path='' as $$select private.platform_hold(kind,target,held)$$;
create function public.platform_plan_save(plan uuid,name text,currency text,monthly_price numeric,additional_branch numeric,active boolean) returns uuid language sql security invoker set search_path='' as $$select private.platform_plan_save(plan,name,currency,monthly_price,additional_branch,active)$$;
create function public.platform_trial_save(organization uuid,plan uuid,days int,stop boolean default false) returns void language sql security invoker set search_path='' as $$select private.platform_trial_save(organization,plan,days,stop)$$;
create function public.platform_market_save(country text,city text,stage text) returns void language sql security invoker set search_path='' as $$select private.platform_market_save(country,city,stage)$$;
create function public.platform_stop_campaign(kind text,campaign uuid) returns void language sql security invoker set search_path='' as $$select private.platform_stop_campaign(kind,campaign)$$;
create function public.platform_org_billing() returns jsonb language sql stable security invoker set search_path='' as $$select private.platform_org_billing()$$;
revoke all on function private.platform_require_admin(),private.platform_log(text,text),private.platform_content_guard(),private.platform_banner_audit() from public,anon,authenticated;
revoke all on function private.platform_dashboard(),private.platform_list(text,text,int),private.platform_review(uuid,text,text),private.platform_hold(text,uuid,boolean),private.platform_plan_save(uuid,text,text,numeric,numeric,boolean),private.platform_trial_save(uuid,uuid,int,boolean),private.platform_market_save(text,text,text),private.platform_stop_campaign(text,uuid),private.platform_org_billing(),
 public.platform_dashboard(),public.platform_list(text,text,int),public.platform_review(uuid,text,text),public.platform_hold(text,uuid,boolean),public.platform_plan_save(uuid,text,text,numeric,numeric,boolean),public.platform_trial_save(uuid,uuid,int,boolean),public.platform_market_save(text,text,text),public.platform_stop_campaign(text,uuid),public.platform_org_billing() from public,anon,authenticated;
grant execute on function private.platform_dashboard(),private.platform_list(text,text,int),private.platform_review(uuid,text,text),private.platform_hold(text,uuid,boolean),private.platform_plan_save(uuid,text,text,numeric,numeric,boolean),private.platform_trial_save(uuid,uuid,int,boolean),private.platform_market_save(text,text,text),private.platform_stop_campaign(text,uuid),private.platform_org_billing(),
 public.platform_dashboard(),public.platform_list(text,text,int),public.platform_review(uuid,text,text),public.platform_hold(text,uuid,boolean),public.platform_plan_save(uuid,text,text,numeric,numeric,boolean),public.platform_trial_save(uuid,uuid,int,boolean),public.platform_market_save(text,text,text),public.platform_stop_campaign(text,uuid),public.platform_org_billing() to authenticated;
