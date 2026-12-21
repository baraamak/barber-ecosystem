-- Platform administration requires server-verified second factor and a live session.
-- Eligibility is intentionally distinct from authorization, permitting first-time enrollment.
create function private.platform_admin_eligible() returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from private.platform_super_admins a join auth.users u on u.id=a.user_id where a.user_id=auth.uid() and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<=now()))
$$;
create function public.platform_admin_eligible() returns boolean language sql stable security invoker set search_path='' as $$select private.platform_admin_eligible()$$;
revoke all on function private.platform_admin_eligible(),public.platform_admin_eligible() from public,anon,authenticated;
grant execute on function private.platform_admin_eligible(),public.platform_admin_eligible() to authenticated;

create function private.platform_mfa_ok() returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(auth.jwt()->>'aal'='aal2',false) and exists(
 select 1 from auth.sessions s where s.id::text=auth.jwt()->>'session_id' and s.user_id=auth.uid() and (s.not_after is null or s.not_after>now())
 ) and exists(select 1 from auth.mfa_factors f where f.user_id=auth.uid() and f.factor_type='totp' and f.status='verified')
$$;
revoke all on function private.platform_mfa_ok() from public,anon,authenticated;
create or replace function private.is_platform_super_admin() returns boolean language sql stable security definer set search_path='' as $$
 select private.platform_admin_eligible() and private.platform_mfa_ok()
$$;
create or replace function private.is_platform_ad_admin() returns boolean language sql stable security definer set search_path='' as $$
 select private.is_platform_super_admin() or (private.platform_mfa_ok() and exists(select 1 from private.platform_ad_admins a join auth.users u on u.id=a.user_id where a.user_id=auth.uid() and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<=now())))
$$;

-- A permissive business-role check was incorrectly OR'ed with creator ownership.
-- Require BOTH; never allow a business account to add memberships in another org.
drop policy "business account required for organization claim" on public.organization_members;
create policy "business account required for organization claim" on public.organization_members as restrictive for insert to authenticated
with check (exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.account_type='shop_owner'));
alter policy "org members read ownership" on public.organization_owners using (
 exists(select 1 from public.organization_members m where m.organization_id=organization_owners.organization_id and m.user_id=(select auth.uid())));
alter policy "org owners manage ownership" on public.organization_owners using (
 exists(select 1 from public.organization_members m where m.organization_id=organization_owners.organization_id and m.user_id=(select auth.uid()) and m.role in ('owner','co_owner')))
 with check (exists(select 1 from public.organization_members m where m.organization_id=organization_owners.organization_id and m.user_id=(select auth.uid()) and m.role in ('owner','co_owner')));
alter policy "org billing roles read subscriptions" on public.organization_subscriptions using (
 exists(select 1 from public.organization_members m where m.organization_id=organization_subscriptions.organization_id and m.user_id=(select auth.uid()) and m.role in ('owner','co_owner','organization_admin','billing_manager')));
-- Existing account type cannot be changed from the client. Account creation still supports each role.
create function private.guard_profile_role() returns trigger language plpgsql set search_path='' as $$
begin if current_user in ('anon','authenticated') and new.account_type is distinct from old.account_type then raise exception 'account_type_locked';end if;return new;end $$;
revoke all on function private.guard_profile_role() from public,anon,authenticated;
create trigger guard_profile_role before update of account_type on public.profiles for each row execute function private.guard_profile_role();
grant usage on schema private to service_role;
create table private.payment_configuration(
 singleton boolean primary key default true check(singleton), provider text, enabled boolean not null default false,
 check(not enabled or (provider is not null and provider~'^[a-z0-9_-]{2,40}$'))
);
insert into private.payment_configuration(singleton) values(true);
create table private.payment_orders(
 id uuid primary key default gen_random_uuid(),
 buyer uuid not null references auth.users(id),
 kind text not null check(kind in ('banner','subscription')),
 banner_id uuid references private.banner_campaigns(id),
 organization_id uuid references public.organizations(id),
 plan_id uuid references private.platform_plans(id),
 amount_minor bigint not null check(amount_minor between 1 and 100000000000),
 currency text not null check(currency='TRY'),
 provider text not null,
 created_at timestamptz not null default now(),
 expires_at timestamptz not null default now()+interval '30 minutes',
 status text not null default 'pending' check(status in ('pending','paid','paid_review','refunded')),
 provider_payment_id text,
 paid_at timestamptz,
 check((kind='banner' and banner_id is not null and organization_id is null and plan_id is null) or (kind='subscription' and banner_id is null and organization_id is not null and plan_id is not null)),
 unique(provider,provider_payment_id)
);
create unique index payment_banner_single on private.payment_orders(banner_id) where status in ('pending','paid','paid_review');
create unique index payment_org_pending on private.payment_orders(organization_id) where status='pending';
create table private.payment_subscription_periods(
 order_id uuid primary key references private.payment_orders(id),
 organization_id uuid not null references public.organizations(id),
 plan_id uuid not null references private.platform_plans(id),
 starts_at timestamptz not null,
 ends_at timestamptz not null,
 revoked_at timestamptz,
 check(ends_at>starts_at)
);
create index payment_subscription_lookup on private.payment_subscription_periods(organization_id,ends_at);
alter table private.payment_configuration enable row level security;
alter table private.payment_orders enable row level security;
alter table private.payment_subscription_periods enable row level security;
revoke all on private.payment_configuration,private.payment_orders,private.payment_subscription_periods from public,anon,authenticated;
alter table private.banner_campaigns add column approved_for_payment_at timestamptz;
alter table private.banner_campaigns drop constraint banner_campaigns_status_check;
alter table private.banner_campaigns add constraint banner_campaigns_status_check check(status in ('awaiting_payment','active_trial','active_paid','stopped','cancelled'));

create function private.banner_payment_review(campaign uuid,approved boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 perform private.platform_require_admin();
 update private.banner_campaigns a set approved_for_payment_at=case when approved then now() end
 where a.id=campaign and a.status='awaiting_payment' and a.quoted_total is not null and a.currency='TRY';
 if not found then raise exception 'invalid_campaign';end if;
 perform private.platform_log(case when approved then 'banner_payment_approve' else 'banner_payment_unapprove' end,campaign::text);
end $$;
create function public.banner_payment_review(campaign uuid,approved boolean) returns void language sql security invoker set search_path='' as $$select private.banner_payment_review(campaign,approved)$$;
revoke all on function private.banner_payment_review(uuid,boolean),public.banner_payment_review(uuid,boolean) from public,anon,authenticated;
grant execute on function private.banner_payment_review(uuid,boolean),public.banner_payment_review(uuid,boolean) to authenticated;

-- An integration layer calls this with a verified user JWT; only computes a server-side quote.
-- Disabled until a provider adapter is configured. No checkout URL or charge is generated here.
create function private.payment_start(kind text,target uuid,plan uuid default null) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); cfg private.payment_configuration%rowtype; a private.banner_campaigns%rowtype; p private.platform_plans%rowtype; result private.payment_orders%rowtype; amount bigint; branches int;
begin
 if actor is null or not exists(select 1 from auth.users u where u.id=actor and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<=now())) then raise exception 'not_authorized';end if;
 select * into cfg from private.payment_configuration where singleton;
 if not cfg.enabled then raise exception 'gateway_not_configured';end if;
 if kind='banner' then
  select * into a from private.banner_campaigns b where b.id=target and b.applicant=actor for update;
  if not found or a.status<>'awaiting_payment' or a.approved_for_payment_at is null or a.quoted_total is null or a.currency<>'TRY'
  or not exists(select 1 from private.banner_policies bp where bp.audience=a.audience and bp.mode in ('direct','google_fallback')) then raise exception 'not_available';end if;
  amount:=(a.quoted_total*100)::bigint;
  select * into result from private.payment_orders o where o.banner_id=target and o.status='pending';
  if not found then insert into private.payment_orders(buyer,kind,banner_id,amount_minor,currency,provider) values(actor,'banner',target,amount,'TRY',cfg.provider) returning * into result;end if;
 elsif kind='subscription' then
  perform 1 from public.organizations o where o.id=target and exists(select 1 from public.organization_members m where m.organization_id=o.id and m.user_id=actor and m.role in ('owner','co_owner','billing_manager')) for update;
  if not found then raise exception 'not_authorized';end if;
  select * into p from private.platform_plans pp where pp.id=plan and pp.active and pp.currency='TRY' for share;
  if not found then raise exception 'invalid_plan';end if;
  select count(*) into branches from public.branches b join public.shops s on s.id=b.shop_id where s.organization_id=target and b.is_active;
  amount:=((p.monthly_price+greatest(branches-1,0)*p.additional_branch)*100)::bigint;
  select * into result from private.payment_orders o where o.organization_id=target and o.status='pending';
  if found and (result.buyer<>actor or result.plan_id<>plan) then raise exception 'pending_order_exists';end if;
  if not found then insert into private.payment_orders(buyer,kind,organization_id,plan_id,amount_minor,currency,provider) values(actor,'subscription',target,plan,amount,'TRY',cfg.provider) returning * into result;end if;
 else raise exception 'invalid_kind';end if;
 if result.expires_at<=now() then raise exception 'expired_order_contact_support';end if;
 return jsonb_build_object('id',result.id,'amount_minor',result.amount_minor,'currency',result.currency,'provider',result.provider,'expires_at',result.expires_at);
end $$;
create function public.payment_start(kind text,target uuid,plan uuid default null) returns jsonb language sql security invoker set search_path='' as $$select private.payment_start(kind,target,plan)$$;
revoke all on function private.payment_start(text,uuid,uuid),public.payment_start(text,uuid,uuid) from public,anon,authenticated;
grant execute on function private.payment_start(text,uuid,uuid),public.payment_start(text,uuid,uuid) to authenticated;

-- Internal trusted payment adapter ONLY. It must verify the provider's signed webhook
-- and independently fetch/verify successful payment, merchant account, amount, currency and order.
-- This function does NOT authenticate webhooks. Never call it directly from a client.
create function private.payment_settle(order_id uuid,provider_name text,reference text,amount_minor bigint,currency text) returns text language plpgsql security definer set search_path='' as $$
declare o private.payment_orders%rowtype; cfg private.payment_configuration%rowtype; a private.banner_campaigns%rowtype; start_at timestamptz; eligible boolean:=false;
begin
 select * into cfg from private.payment_configuration where singleton;
 if not cfg.enabled or cfg.provider is distinct from provider_name then raise exception 'gateway_not_configured';end if;
 select * into o from private.payment_orders x where x.id=order_id for update;
 if not found or o.provider is distinct from provider_name or o.amount_minor is distinct from payment_settle.amount_minor or o.currency is distinct from payment_settle.currency or reference is null or length(reference) not between 1 and 200 then raise exception 'payment_mismatch';end if;
 if o.status<>'pending' then
  if o.provider_payment_id=reference and o.status in ('paid','paid_review') then return o.status;end if;
  raise exception 'payment_already_processed';
 end if;
 if o.kind='banner' then
  select * into a from private.banner_campaigns b where b.id=o.banner_id for update;
  eligible:=o.expires_at>now() and a.status='awaiting_payment' and a.approved_for_payment_at is not null and a.applicant=o.buyer and (a.quoted_total*100)::bigint=o.amount_minor and a.currency=o.currency and exists(select 1 from private.banner_policies bp where bp.audience=a.audience and bp.mode in ('direct','google_fallback'));
  if eligible then update private.banner_campaigns b set status='active_paid',starts_at=now(),ends_at=now()+make_interval(days=>a.days) where b.id=a.id;end if;
 else
  perform 1 from public.organizations x where x.id=o.organization_id for update;
  eligible:=o.expires_at>now() and exists(select 1 from public.organization_members m where m.organization_id=o.organization_id and m.user_id=o.buyer and m.role in ('owner','co_owner','billing_manager'));
  if eligible then
   select greatest(now(),coalesce(max(e.ends_at),now())) into start_at from private.payment_subscription_periods e where e.organization_id=o.organization_id and e.revoked_at is null;
   insert into private.payment_subscription_periods values(o.id,o.organization_id,o.plan_id,start_at,start_at+interval '1 month',null);
  end if;
 end if;
 update private.payment_orders x set status=case when eligible then 'paid' else 'paid_review' end,provider_payment_id=reference,paid_at=now() where x.id=o.id returning x.status into o.status;
 return o.status;
end $$;
create function public.payment_settle(order_id uuid,provider_name text,reference text,amount_minor bigint,currency text) returns text language sql security invoker set search_path='' as $$select private.payment_settle(order_id,provider_name,reference,amount_minor,currency)$$;
revoke all on function private.payment_settle(uuid,text,text,bigint,text),public.payment_settle(uuid,text,text,bigint,text) from public,anon,authenticated;
grant execute on function private.payment_settle(uuid,text,text,bigint,text),public.payment_settle(uuid,text,text,bigint,text) to service_role;

-- Refunds/chargebacks revoke purchased access; the adapter must independently verify them.
create function private.payment_refund(order_id uuid,provider_name text,reference text) returns void language plpgsql security definer set search_path='' as $$
declare o private.payment_orders%rowtype;
begin
 select * into o from private.payment_orders x where x.id=order_id for update;
 if not found or o.provider is distinct from provider_name or o.provider_payment_id is distinct from reference or reference is null or o.status not in ('paid','paid_review','refunded') then raise exception 'payment_mismatch';end if;
 if o.status='refunded' then return;end if;
 if o.kind='banner' and o.status='paid' then update private.banner_campaigns b set status='stopped' where b.id=o.banner_id and b.status='active_paid';
 else update private.payment_subscription_periods e set revoked_at=now() where e.order_id=o.id;end if;
 update private.payment_orders x set status='refunded' where x.id=o.id;
end $$;
create function public.payment_refund(order_id uuid,provider_name text,reference text) returns void language sql security invoker set search_path='' as $$select private.payment_refund(order_id,provider_name,reference)$$;
revoke all on function private.payment_refund(uuid,text,text),public.payment_refund(uuid,text,text) from public,anon,authenticated;
grant execute on function private.payment_refund(uuid,text,text),public.payment_refund(uuid,text,text) to service_role;

create function private.payment_history() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('gateway_enabled',(select enabled from private.payment_configuration where singleton),
 'orders',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (
 select o.id,o.kind,o.amount_minor,o.currency,o.status,o.created_at,o.paid_at from private.payment_orders o
 where auth.uid() is not null and (o.buyer=auth.uid() or private.is_platform_super_admin()) order by o.created_at desc limit 100) q),'[]'::jsonb))
$$;
create function public.payment_history() returns jsonb language sql stable security invoker set search_path='' as $$select private.payment_history()$$;
revoke all on function private.payment_history(),public.payment_history() from public,anon,authenticated;
grant execute on function private.payment_history(),public.payment_history() to authenticated;

create or replace function private.banner_settings()
returns jsonb language sql stable security definer set search_path='' as $$
 select case when not coalesce(private.banner_can_apply(),false) then null else jsonb_build_object(
 'admin',private.is_platform_ad_admin(),
 'policies',(select jsonb_agg(to_jsonb(p) order by p.audience) from private.banner_policies p),
 'campaigns',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id) from (
 select a.id,a.advertiser,a.title,a.message,a.target_url,a.image_data,a.audience,a.days,a.quoted_total,a.currency,a.created_at,a.starts_at,a.ends_at,a.approved_for_payment_at,
 case when a.status in ('active_trial','active_paid') and a.ends_at<=now() then 'expired' else a.status end status,
 (select count(*) from private.banner_events e where e.campaign_id=a.id) impressions,
 (select count(*) from private.banner_events e where e.campaign_id=a.id and e.clicked) clicks
 from private.banner_campaigns a where a.applicant=auth.uid() or private.is_platform_ad_admin()
 order by a.created_at desc,a.id limit 50) q),'[]'::jsonb)) end
$$;

create or replace function private.banner_stop(campaign uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
 update private.banner_campaigns a set status=case when a.status='awaiting_payment' then 'cancelled' else 'stopped' end
 where a.id=campaign and (a.applicant=auth.uid() or private.is_platform_ad_admin()) and a.status in ('awaiting_payment','active_trial','active_paid');
 if not found then raise exception 'not_authorized';end if;
end $$;

create or replace function private.banner_pick_for(audience text,viewer uuid) returns jsonb language sql stable security definer set search_path='' as $$
 with policy as (select * from private.banner_policies p where p.audience=banner_pick_for.audience),
 chosen as (select a.id,a.advertiser,a.title,a.message,a.target_url,a.image_data,a.status from private.banner_campaigns a join policy p on p.audience=a.audience
 where p.mode in ('direct','google_fallback') and a.status in ('active_trial','active_paid') and a.starts_at<=now() and a.ends_at>now() and viewer is not null
 order by md5(a.id::text||viewer::text||date_trunc('hour',now())::text),a.id limit 1)
 select coalesce((select jsonb_build_object('source',case when c.status='active_paid' then 'direct_paid' else 'direct_trial' end,'creative',to_jsonb(c)) from chosen c),
 (select jsonb_build_object('source',case when p.mode in ('google_fallback','google_only') then 'google_pending' else 'empty' end) from policy p),jsonb_build_object('source','empty'))
$$;

create or replace function private.banner_record_for(audience text,campaign uuid,viewer uuid,clicked boolean) returns void language plpgsql security definer set search_path='' as $$
declare day_utc date:=(now() at time zone 'UTC')::date; digest bytea;
begin
 if campaign is null or viewer is null then return;end if;
 digest:=sha256(convert_to(campaign::text||day_utc::text||viewer::text,'UTF8'));
 if not exists(select 1 from private.banner_campaigns a join private.banner_policies p on p.audience=a.audience where a.id=campaign and a.audience=banner_record_for.audience and p.mode in ('direct','google_fallback') and a.status in ('active_trial','active_paid') and a.starts_at<=now() and a.ends_at>now()) then return;end if;
 if coalesce(clicked,false) then update private.banner_events e set clicked=true where e.campaign_id=campaign and e.day=day_utc and e.viewer_hash=digest;
 else insert into private.banner_events(campaign_id,day,viewer_hash) values(campaign,day_utc,digest) on conflict do nothing;end if;
end $$;

create or replace function private.platform_list(kind text,search text default '',page_offset int default 0) returns jsonb language plpgsql stable security definer set search_path='' as $$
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
 select a.id,a.title,a.advertiser,a.audience,a.quoted_total,a.currency,case when a.status in ('active_trial','active_paid') and a.ends_at<=now() then 'expired' else a.status end status,a.created_at,a.ends_at,
 (select count(*) from private.banner_events e where e.campaign_id=a.id) impressions,(select count(*) from private.banner_events e where e.campaign_id=a.id and e.clicked) clicks
 from private.banner_campaigns a where term='' or strpos(lower(concat_ws(' ',a.title,a.advertiser,a.audience)),term)>0 order by a.created_at desc,a.id limit 30 offset off) q;
 elsif kind='audit' then
 select coalesce(jsonb_agg(to_jsonb(q) order by q.id desc),'[]'::jsonb) into result from (select a.id,a.action,a.target,a.created_at,u.email actor from private.platform_audit a left join auth.users u on u.id=a.actor where term='' or strpos(lower(concat_ws(' ',a.action,a.target)),term)>0 order by a.id desc limit 30 offset off) q;
 else raise exception 'invalid_kind';end if;
 return result;
end $$;

create or replace function private.banner_pick(viewer uuid) returns jsonb language sql stable security definer set search_path='' as $$select private.banner_pick_for(private.banner_audience(),coalesce(auth.uid(),viewer))$$;
create or replace function private.banner_event(campaign uuid,viewer uuid,clicked boolean default false) returns void language sql security definer set search_path='' as $$select private.banner_record_for(private.banner_audience(),campaign,coalesce(auth.uid(),viewer),clicked)$$;
create or replace function private.platform_org_billing() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('organization',o.name,'plan',p.name,'currency',p.currency,'monthly_price',p.monthly_price,'additional_branch',p.additional_branch,'ends_at',coalesce(e.ends_at,t.ends_at),
 'status',case when e.order_id is not null then 'paid' when t.organization_id is null then 'unassigned' when t.stopped_at is not null then 'ended' when t.ends_at<=now() then 'expired' else 'trial' end) order by o.name),'[]'::jsonb)
 from public.organizations o join public.organization_members m on m.organization_id=o.id
 left join private.platform_trials t on t.organization_id=o.id
 left join lateral (select pp.* from private.payment_subscription_periods pp where pp.organization_id=o.id and pp.revoked_at is null and pp.starts_at<=now() and pp.ends_at>now() order by pp.ends_at desc limit 1) e on true
 left join private.platform_plans p on p.id=coalesce(e.plan_id,t.plan_id)
 where m.user_id=auth.uid() and m.role in ('owner','co_owner','organization_admin','billing_manager')
$$;
