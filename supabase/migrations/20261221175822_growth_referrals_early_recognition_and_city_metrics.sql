-- Referral attribution is captured at auth-user creation, not from mutable client claims.
-- Recognition and approved invitations are non-financial. No credit, entitlement or payment is created.
create table private.growth_settings(
 singleton boolean primary key default true check(singleton),
 accepting boolean not null default true,
 early_enabled boolean not null default false
);
insert into private.growth_settings default values;
create table private.growth_codes(
 user_id uuid primary key references auth.users(id) on delete cascade,
 code uuid unique not null default gen_random_uuid(),
 created_at timestamptz not null default now()
);
create table private.growth_referrals(
 invited_id uuid primary key references auth.users(id) on delete cascade,
 inviter_id uuid not null references auth.users(id) on delete cascade,
 created_at timestamptz not null default now(),
 state text not null default 'pending' check(state in ('pending','approved','rejected')),
 reviewed_at timestamptz,
 check(invited_id<>inviter_id),
 check((state='pending' and reviewed_at is null) or (state<>'pending' and reviewed_at is not null))
);
create index growth_referrer_idx on private.growth_referrals(inviter_id,created_at desc);
create index growth_review_idx on private.growth_referrals(state,created_at desc);
create table private.growth_locations(
 user_id uuid primary key references auth.users(id) on delete cascade,
 country text not null check(length(btrim(country)) between 2 and 100),
 city text not null check(length(btrim(city)) between 2 and 100),
 updated_at timestamptz not null default now()
);
create table private.growth_recognition(
 user_id uuid primary key references auth.users(id) on delete cascade,
 granted_at timestamptz not null default now()
);
alter table private.growth_settings enable row level security;
alter table private.growth_codes enable row level security;
alter table private.growth_referrals enable row level security;
alter table private.growth_locations enable row level security;
alter table private.growth_recognition enable row level security;
revoke all on private.growth_settings,private.growth_codes,private.growth_referrals,private.growth_locations,private.growth_recognition from public,anon,authenticated;

create function private.growth_verified(actor uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from auth.users u join public.profiles p on p.id=u.id where u.id=actor and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<=now()) and p.account_type::text in ('customer','barber','shop_owner','supplier'))
$$;
-- Activity evidence is a screening step, not a fraud-proof entitlement; admin reviews it.
create function private.growth_activity(actor uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select private.growth_verified(actor) and (
 exists(select 1 from private.checkout_receipts r join public.appointments a on a.id=r.appointment_id join public.profiles p on p.id=actor
  where a.status='completed' and r.paid>0 and r.customer_user_id is not null and r.customer_user_id<>a.barber_user_id
  and r.completed_at >= coalesce((select u.created_at from auth.users u where u.id=actor),'-infinity'::timestamptz)
  and not exists(select 1 from private.walkin_visits w where w.appointment_id=a.id and w.state<>'done')
  and ((p.account_type::text='customer' and r.customer_user_id=actor) or
       (p.account_type::text='barber' and r.completed_by=actor and a.barber_user_id=actor) or
       (p.account_type::text='shop_owner' and exists(select 1 from public.shops s join public.organization_members m on m.organization_id=s.organization_id where s.id=r.shop_id and m.user_id=actor and m.role::text in ('owner','co_owner') and m.joined_at<=r.completed_at))))
 or exists(select 1 from private.supplier_stores s join private.supplier_products p on p.store_id=s.id join public.profiles pr on pr.id=actor where s.owner_id=actor and s.published and p.published and pr.account_type::text='supplier')
 )
$$;
create function private.growth_capture_signup() returns trigger language plpgsql security definer set search_path='' as $$
declare token text; source_id uuid;
begin
 token:=lower(btrim(coalesce(new.raw_user_meta_data->>'referral_code','')));
 if token !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return new;end if;
 if not (select accepting from private.growth_settings where singleton) then return new;end if;
 select c.user_id into source_id from private.growth_codes c where c.code=token::uuid and c.user_id<>new.id and c.created_at<=coalesce(new.created_at,now()) and private.growth_verified(c.user_id);
 if source_id is not null then insert into private.growth_referrals(invited_id,inviter_id) values(new.id,source_id) on conflict(invited_id) do nothing;end if;
 return new;
exception when others then
 -- Referral bookkeeping must never prevent an otherwise legitimate signup.
 raise warning 'Growth referral capture skipped';return new;
end $$;
create trigger growth_capture_at_signup after insert on auth.users for each row execute function private.growth_capture_signup();

create function private.growth_my(action text default 'settings',payload jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); cfg private.growth_settings%rowtype; co text; ci text;
begin
 if actor is null then raise exception 'not_authorized';end if;
 if not private.growth_verified(actor) then return jsonb_build_object('eligible',false);end if;
 select * into cfg from private.growth_settings where singleton;
 if action='generate' then
  if not cfg.accepting then raise exception 'referrals_paused';end if;
  insert into private.growth_codes(user_id) values(actor) on conflict(user_id) do nothing;
 elsif action='location' then
  co:=btrim(coalesce(payload->>'country',''));ci:=btrim(coalesce(payload->>'city',''));
  if co='' and ci='' then delete from private.growth_locations where user_id=actor;
  elsif length(co) between 2 and 100 and length(ci) between 2 and 100 then
   insert into private.growth_locations(user_id,country,city) values(actor,co,ci) on conflict(user_id) do update set country=excluded.country,city=excluded.city,updated_at=now();
  else raise exception 'invalid_location';end if;
 elsif action<>'settings' then raise exception 'invalid_action';end if;
 return jsonb_build_object('eligible',true,'accepting',cfg.accepting,'early_enabled',cfg.early_enabled,
  'code',(select code from private.growth_codes where user_id=actor),
  'joined',(select count(*) from private.growth_referrals r where r.inviter_id=actor),
  'confirmed',(select count(*) from private.growth_referrals r where r.inviter_id=actor and private.growth_verified(r.invited_id)),
  'approved',(select count(*) from private.growth_referrals r where r.inviter_id=actor and r.state='approved' and private.growth_verified(r.invited_id)),
  'invited_state',(select state from private.growth_referrals where invited_id=actor),
  'early',exists(select 1 from private.growth_recognition where user_id=actor),
  'location',(select jsonb_build_object('country',l.country,'city',l.city) from private.growth_locations l where l.user_id=actor));
end $$;

create function private.growth_admin(action text default 'settings',payload jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare target uuid; decision text; active boolean; early boolean; off int:=coalesce((payload->>'offset')::int,0); q text:=lower(btrim(coalesce(payload->>'search',''))); result jsonb;
begin
 perform private.platform_require_admin();
 if off<0 or off>1000000 or length(q)>100 then raise exception 'invalid_filter';end if;
 if action='settings' then
  return jsonb_build_object('accepting',(select accepting from private.growth_settings where singleton),'early_enabled',(select early_enabled from private.growth_settings where singleton),
   'codes',(select count(*) from private.growth_codes),'joined',(select count(*) from private.growth_referrals),
   'confirmed',(select count(*) from private.growth_referrals r where private.growth_verified(r.invited_id)),
   'approved',(select count(*) from private.growth_referrals r where r.state='approved' and private.growth_verified(r.invited_id)),
   'early',(select count(*) from private.growth_recognition),'located',(select count(*) from private.growth_locations l where private.growth_verified(l.user_id)));
 elsif action='configure' then
  active:=(payload->>'accepting')::boolean;early:=(payload->>'early_enabled')::boolean;
  update private.growth_settings set accepting=active,early_enabled=early where singleton;
  perform private.platform_log('growth_settings',active::text||'/'||early::text);
 elsif action='review' then
  target:=(payload->>'invited_id')::uuid;decision:=payload->>'state';
  if decision not in ('approved','rejected') or decision is null then raise exception 'invalid_review';end if;
  if decision='approved' and (not private.growth_activity(target) or not exists(select 1 from private.growth_referrals r where r.invited_id=target and private.growth_verified(r.inviter_id))) then raise exception 'activity_required';end if;
  update private.growth_referrals set state=decision,reviewed_at=now() where invited_id=target;
  if not found then raise exception 'not_found';end if;
  perform private.platform_log('growth_referral_'||decision,target::text);
 elsif action='recognition' then
  target:=(payload->>'user_id')::uuid;active:=(payload->>'grant')::boolean;
  if active is null then raise exception 'invalid_review';end if;
  if active then
   if not (select early_enabled from private.growth_settings where singleton) or not private.growth_activity(target) then raise exception 'activity_required';end if;
   insert into private.growth_recognition(user_id) values(target) on conflict(user_id) do nothing;
  else delete from private.growth_recognition where user_id=target;end if;
  perform private.platform_log(case when active then 'growth_early_grant' else 'growth_early_revoke' end,target::text);
 elsif action='referrals' then
  select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) into result from (
   select r.invited_id,r.state,r.created_at,coalesce(p.display_name,'حساب جديد') invited_name,coalesce(p.account_type::text,'unknown') invited_role,
    coalesce(i.display_name,'—') inviter_name,private.growth_verified(r.invited_id) verified,private.growth_verified(r.inviter_id) inviter_verified,private.growth_activity(r.invited_id) activity,
    l.country,l.city
   from private.growth_referrals r left join public.profiles p on p.id=r.invited_id left join public.profiles i on i.id=r.inviter_id left join private.growth_locations l on l.user_id=r.invited_id
   where q='' or strpos(lower(concat_ws(' ',p.display_name,i.display_name,l.country,l.city)),q)>0 order by r.created_at desc,r.invited_id limit 30 offset off
  ) x;return result;
 elsif action='candidates' then
  select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) into result from (
   select p.id user_id,p.display_name,p.account_type::text role,u.created_at,private.growth_activity(p.id) activity,exists(select 1 from private.growth_recognition g where g.user_id=p.id) early,
   l.country,l.city from public.profiles p join auth.users u on u.id=p.id left join private.growth_locations l on l.user_id=p.id
   where private.growth_verified(p.id) and (q='' or strpos(lower(concat_ws(' ',p.display_name,l.country,l.city)),q)>0) order by u.created_at desc,p.id limit 30 offset off
  ) x;return result;
 elsif action='cities' then
  -- Self-declared city for confirmed accounts; separately count actual active branches.
  with users_by_city as (
   select lower(btrim(coalesce(l.country,''))) ck,lower(btrim(coalesce(l.city,''))) tk,min(l.country) country,min(l.city) city,
    count(*) accounts,count(*) filter(where p.account_type::text='customer') customers,count(*) filter(where p.account_type::text='barber') barbers,
    count(*) filter(where p.account_type::text='shop_owner') owners,count(*) filter(where p.account_type::text='supplier') suppliers,
    count(*) filter(where u.created_at>=now()-interval '30 days') new_30d,count(r.invited_id) referred,count(*) filter(where r.state='approved') approved
   from public.profiles p join auth.users u on u.id=p.id left join private.growth_locations l on l.user_id=p.id left join private.growth_referrals r on r.invited_id=p.id
   where private.growth_verified(p.id) group by 1,2
  ), branches_by_city as (
   select lower(btrim(coalesce(b.country,''))) ck,lower(btrim(coalesce(b.city,''))) tk,min(b.country) country,min(b.city) city,count(*) branches
   from public.branches b where b.is_active group by 1,2
  ), locations as (
   select coalesce(u.country,b.country,'') country,coalesce(u.city,b.city,'') city,coalesce(u.accounts,0) accounts,coalesce(u.customers,0) customers,coalesce(u.barbers,0) barbers,
   coalesce(u.owners,0) owners,coalesce(u.suppliers,0) suppliers,coalesce(u.new_30d,0) new_30d,coalesce(u.referred,0) referred,coalesce(u.approved,0) approved,coalesce(b.branches,0) branches
   from users_by_city u full join branches_by_city b on u.ck=b.ck and u.tk=b.tk
  )
  select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) into result from (select * from locations where q='' or strpos(lower(concat_ws(' ',country,city)),q)>0 order by accounts desc,branches desc,country,city limit 30 offset off) x;
  return result;
 else raise exception 'invalid_action';end if;
 return jsonb_build_object('saved',true);
end $$;
create function public.growth_my(action text default 'settings',payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select private.growth_my(action,payload)$$;
create function public.growth_admin(action text default 'settings',payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select private.growth_admin(action,payload)$$;
revoke all on function private.growth_verified(uuid),private.growth_activity(uuid),private.growth_capture_signup(),private.growth_my(text,jsonb),private.growth_admin(text,jsonb),public.growth_my(text,jsonb),public.growth_admin(text,jsonb) from public,anon,authenticated;
grant execute on function private.growth_my(text,jsonb),private.growth_admin(text,jsonb),public.growth_my(text,jsonb),public.growth_admin(text,jsonb) to authenticated;
