-- Separate least-privilege branch access, not organization/shop membership.
create table private.branch_operations_config (
 branch_id uuid primary key references public.branches(id) on delete cascade,
 time_zone text not null default 'Europe/Istanbul'
);
create table private.cashier_invites (
 id uuid primary key default gen_random_uuid(), branch_id uuid not null references public.branches(id) on delete cascade,
 email text not null check(length(email) between 3 and 254), code_hash bytea not null unique,
 created_by uuid references auth.users(id) on delete set null, created_at timestamptz not null default now(),
 expires_at timestamptz not null default (now()+interval '24 hours'), used_at timestamptz, revoked_at timestamptz
);
create table private.branch_cashiers (
 id uuid primary key default gen_random_uuid(), branch_id uuid not null references public.branches(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade, granted_at timestamptz not null default now(),
 revoked_at timestamptz, unique(branch_id,user_id)
);
create table private.branch_display_devices (
 id uuid primary key default gen_random_uuid(), branch_id uuid not null references public.branches(id) on delete cascade,
 label text not null check(length(label) between 2 and 80), created_at timestamptz not null default now(),
 pair_hash bytea not null unique, pair_expires timestamptz not null default (now()+interval '15 minutes'),
 access_hash bytea unique, paired_at timestamptz, access_expires timestamptz, revoked_at timestamptz
);
create index cashier_invites_branch_idx on private.cashier_invites(branch_id);
create index branch_cashiers_user_idx on private.branch_cashiers(user_id) where revoked_at is null;
create index branch_display_devices_branch_idx on private.branch_display_devices(branch_id);
alter table private.branch_operations_config enable row level security;
alter table private.cashier_invites enable row level security;
alter table private.branch_cashiers enable row level security;
alter table private.branch_display_devices enable row level security;
revoke all on private.branch_operations_config,private.cashier_invites,private.branch_cashiers,private.branch_display_devices from public,anon,authenticated;

-- Creating a business is reserved for a registered business account; cashier invitations never confer membership.
create policy "business account required for organization creation" on public.organizations as restrictive for insert to authenticated
 with check (exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.account_type='shop_owner'));
create policy "business account required for organization claim" on public.organization_members as restrictive for insert to authenticated
 with check (exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.account_type='shop_owner'));

create function private.ops_manages_branch(target uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.branches b join public.shops s on s.id=b.shop_id
 join public.organization_members m on m.organization_id=s.organization_id
 join public.profiles p on p.id=m.user_id
 where b.id=target and b.is_active and m.user_id=auth.uid() and p.account_type='shop_owner' and m.role in ('owner','co_owner','organization_admin'))
$$;
create function private.ops_hash(code uuid) returns bytea language sql immutable strict set search_path='' as $$
 select extensions.digest(code::text,'sha256')
$$;
create function private.ops_zone(target uuid) returns text language sql stable security definer set search_path='' as $$
 select coalesce((select c.time_zone from private.branch_operations_config c where c.branch_id=target),'Europe/Istanbul')
$$;
create function private.ops_set_zone(branch uuid,zone text) returns void language plpgsql security definer set search_path='' as $$
begin
 if not private.ops_manages_branch(branch) then raise exception 'not_authorized';end if;
 if length(zone)>80 or not exists(select 1 from pg_catalog.pg_timezone_names t where t.name=zone) then raise exception 'invalid_timezone';end if;
 insert into private.branch_operations_config(branch_id,time_zone) values(branch,zone)
 on conflict(branch_id) do update set time_zone=excluded.time_zone;
end $$;
create function private.ops_owner_settings() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('branches',coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'name',b.name,'shop',s.name,'time_zone',private.ops_zone(b.id)) order by s.name,b.name)
 from public.branches b join public.shops s on s.id=b.shop_id where private.ops_manages_branch(b.id)),'[]'::jsonb),
 'invites',coalesce((select jsonb_agg(jsonb_build_object('id',i.id,'branch_id',i.branch_id,'email',i.email,'expires_at',i.expires_at) order by i.created_at desc)
 from private.cashier_invites i where private.ops_manages_branch(i.branch_id) and i.used_at is null and i.revoked_at is null and i.expires_at>now()),'[]'::jsonb),
 'cashiers',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'branch_id',c.branch_id,'name',p.display_name,'email',u.email) order by c.granted_at desc)
 from private.branch_cashiers c join public.profiles p on p.id=c.user_id join auth.users u on u.id=c.user_id where private.ops_manages_branch(c.branch_id) and c.revoked_at is null),'[]'::jsonb),
 'devices',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'branch_id',d.branch_id,'label',d.label,'paired',d.paired_at is not null,'expires_at',coalesce(d.access_expires,d.pair_expires)) order by d.created_at desc)
 from private.branch_display_devices d where private.ops_manages_branch(d.branch_id) and d.revoked_at is null and coalesce(d.access_expires,d.pair_expires)>now()),'[]'::jsonb))
$$;

create function private.ops_cashier_invite(branch uuid,email text) returns uuid language plpgsql security definer set search_path='' as $$
declare code uuid:=gen_random_uuid(); address text:=lower(btrim(email));
begin
 if not private.ops_manages_branch(branch) then raise exception 'not_authorized';end if;
 if address is null or length(address)>254 or address !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'invalid_email';end if;
 -- Serialize invitation issuance for a single branch and invalidate previous outstanding invitations for the same email.
 perform 1 from public.branches b where b.id=branch for update;
 if (select count(*) from private.cashier_invites i where i.branch_id=branch and i.revoked_at is null and i.used_at is null and i.expires_at>now() and i.email<>address)>=20 then raise exception 'invite_limit';end if;
 update private.cashier_invites i set revoked_at=now() where i.branch_id=branch and i.email=address and i.used_at is null and i.revoked_at is null;
 insert into private.cashier_invites(branch_id,email,code_hash,created_by) values(branch,address,private.ops_hash(code),auth.uid());
 return code;
end $$;
create function private.ops_cashier_join(code uuid) returns void language plpgsql security definer set search_path='' as $$
declare address text; target uuid;
begin
 select lower(u.email) into address from auth.users u join public.profiles p on p.id=u.id
 where u.id=auth.uid() and p.account_type='cashier' and u.email_confirmed_at is not null;
 if not found then raise exception 'cashier_verified_required';end if;
 update private.cashier_invites i set used_at=now()
 where i.code_hash=private.ops_hash(code) and i.email=address and i.revoked_at is null and i.used_at is null and i.expires_at>now()
 and exists(select 1 from public.branches b where b.id=i.branch_id and b.is_active)
 returning i.branch_id into target;
 if not found then raise exception 'invalid_invite';end if;
 insert into private.branch_cashiers(branch_id,user_id) values(target,auth.uid())
 on conflict(branch_id,user_id) do update set revoked_at=null,granted_at=now();
end $$;
create function private.ops_cashier_branches() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'name',b.name,'shop',s.name,'time_zone',private.ops_zone(b.id)) order by s.name,b.name),'[]'::jsonb)
 from private.branch_cashiers c join public.branches b on b.id=c.branch_id join public.shops s on s.id=b.shop_id
 join public.profiles p on p.id=c.user_id where c.user_id=auth.uid() and c.revoked_at is null and b.is_active and p.account_type='cashier'
$$;
create function private.ops_device_create(branch uuid,label text) returns uuid language plpgsql security definer set search_path='' as $$
declare code uuid:=gen_random_uuid();
begin
 if not private.ops_manages_branch(branch) then raise exception 'not_authorized';end if;
 perform 1 from public.branches b where b.id=branch for update;
 if (select count(*) from private.branch_display_devices d where d.branch_id=branch and d.revoked_at is null and coalesce(d.access_expires,d.pair_expires)>now())>=10 then raise exception 'device_limit';end if;
 insert into private.branch_display_devices(branch_id,label,pair_hash) values(branch,btrim(label),private.ops_hash(code));return code;
end $$;
create function private.ops_device_pair(code uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare access uuid:=gen_random_uuid();
begin
 update private.branch_display_devices d set access_hash=private.ops_hash(access),paired_at=now(),access_expires=now()+interval '30 days'
 where d.pair_hash=private.ops_hash(code) and d.revoked_at is null and d.paired_at is null and d.pair_expires>now()
 and exists(select 1 from public.branches b where b.id=d.branch_id and b.is_active);
 if not found then raise exception 'invalid_pairing';end if;
 return access;
end $$;
create function private.ops_revoke(kind text,item uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 if kind='cashier' then
 update private.branch_cashiers c set revoked_at=now() where c.id=item and c.revoked_at is null and private.ops_manages_branch(c.branch_id);
 elsif kind='invite' then
 update private.cashier_invites i set revoked_at=now() where i.id=item and i.used_at is null and i.revoked_at is null and private.ops_manages_branch(i.branch_id);
 elsif kind='device' then
 update private.branch_display_devices d set revoked_at=now() where d.id=item and d.revoked_at is null and private.ops_manages_branch(d.branch_id);
 else raise exception 'invalid_kind';end if;
 if not found then raise exception 'not_authorized';end if;
end $$;

-- A schedule is intentionally free of customer names, amounts, customer IDs and phone numbers.
-- Unpublished gaps are not inferred to be available; only eligible published slots appear.
create function private.ops_schedule(target uuid) returns jsonb language sql stable security definer set search_path='' as $$
 with config as (select b.id,b.name,s.name shop,private.ops_zone(b.id) zone from public.branches b join public.shops s on s.id=b.shop_id where b.id=target and b.is_active),
 bounds as (select c.*, (now() at time zone c.zone)::date local_day, ((now() at time zone c.zone)::date::timestamp at time zone c.zone) start_at,
 (((now() at time zone c.zone)::date+2)::timestamp at time zone c.zone) end_at from config c),
 events as (
 select a.barber_user_id barber_id,coalesce(p.display_name,'حلاق') barber,a.starts_at,a.ends_at,coalesce(s.name,'خدمة') service,a.status::text state
 from bounds d join public.appointments a on a.branch_id=d.id left join public.profiles p on p.id=a.barber_user_id left join public.services s on s.id=a.service_id
 where a.starts_at<d.end_at and a.ends_at>d.start_at and a.status in ('pending','confirmed','completed','no_show') and a.barber_user_id is not null
 union all
 select t.barber_id,p.display_name,t.starts_at,t.starts_at+make_interval(mins=>s.duration_minutes),s.name,'available'
 from bounds d join public.services s on s.branch_id=d.id join public.offered_times t on t.service_id=s.id
 join public.branch_barbers bb on bb.branch_id=d.id and bb.barber_user_id=t.barber_id join public.profiles p on p.id=t.barber_id
 join public.branches b on b.id=d.id join public.shops sh on sh.id=b.shop_id
 where bb.is_active and s.is_active and sh.public_listing and t.starts_at>=now() and t.starts_at<d.end_at and t.starts_at<=now()+interval '72 hours'
 and not exists(select 1 from public.appointments a where a.barber_user_id=t.barber_id and a.status in ('pending','confirmed')
 and tstzrange(a.starts_at,a.ends_at,'[)') && tstzrange(t.starts_at,t.starts_at+make_interval(mins=>s.duration_minutes),'[)'))
 ),
 roster as (select bb.barber_user_id barber_id,p.display_name barber from bounds d join public.branch_barbers bb on bb.branch_id=d.id join public.profiles p on p.id=bb.barber_user_id where bb.is_active
 union select e.barber_id,e.barber from events e)
 select jsonb_build_object('branch',d.name,'shop',d.shop,'time_zone',d.zone,'today',d.local_day,'tomorrow',d.local_day+1,'generated_at',now(),
 'barbers',coalesce((select jsonb_agg(to_jsonb(r) order by r.barber,r.barber_id) from roster r),'[]'::jsonb),
 'events',coalesce((select jsonb_agg(to_jsonb(e) order by e.starts_at,e.barber_id) from events e),'[]'::jsonb)) from bounds d
$$;
create function private.ops_owner_overview(branch uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin if not private.ops_manages_branch(branch) then raise exception 'not_authorized';end if;return private.ops_schedule(branch);end $$;
create function private.ops_device_data(access_key uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select private.ops_schedule(d.branch_id) from private.branch_display_devices d where d.access_hash=private.ops_hash(access_key)
 and d.revoked_at is null and d.paired_at is not null and d.access_expires>now()
$$;
create function private.ops_cashier_data(branch uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare zone text; first_day date; start_at timestamptz; tomorrow_at timestamptz; end_at timestamptz; result jsonb;
begin
 if not exists(select 1 from private.branch_cashiers c join public.branches b on b.id=c.branch_id join public.profiles p on p.id=c.user_id where c.branch_id=branch and c.user_id=auth.uid() and c.revoked_at is null and b.is_active and p.account_type='cashier') then raise exception 'not_authorized';end if;
 zone:=private.ops_zone(branch);first_day:=(now() at time zone zone)::date;
 start_at:=first_day::timestamp at time zone zone;tomorrow_at:=(first_day+1)::timestamp at time zone zone;end_at:=(first_day+2)::timestamp at time zone zone;
 select jsonb_build_object('branch',b.name,'shop',s.name,'time_zone',zone,'today',first_day,'tomorrow',first_day+1,'generated_at',now(),
 'appointments',coalesce((select jsonb_agg(to_jsonb(q) order by q.starts_at,q.id) from (
 select a.id,a.starts_at,a.ends_at,a.status::text status,c.display_name customer,p.display_name barber,v.name service,a.price_at_booking booking_price,a.booking_currency
 from public.appointments a join public.customers c on c.id=a.customer_id left join public.profiles p on p.id=a.barber_user_id left join public.services v on v.id=a.service_id
 where a.branch_id=branch and a.starts_at<end_at and a.ends_at>start_at order by a.starts_at,a.id limit 300) q),'[]'::jsonb),
 'receipts',coalesce((select jsonb_agg(to_jsonb(q) order by q.completed_at desc,q.id) from (
 select a.id,r.completed_at,c.display_name customer,p.display_name barber,v.name service,r.currency,r.gross,r.discount,r.paid,r.paid_extras,r.complimentary_service
 from private.checkout_receipts r join public.appointments a on a.id=r.appointment_id join public.customers c on c.id=a.customer_id left join public.profiles p on p.id=a.barber_user_id left join public.services v on v.id=a.service_id
 where a.branch_id=branch and r.completed_at>=start_at and r.completed_at<tomorrow_at order by r.completed_at desc,a.id limit 300) q),'[]'::jsonb),
 'totals',coalesce((select jsonb_agg(to_jsonb(q) order by q.currency) from (
 select r.currency,count(*) receipt_count,sum(r.gross) gross,sum(r.discount) discount,sum(r.paid) paid
 from private.checkout_receipts r join public.appointments a on a.id=r.appointment_id
 where a.branch_id=branch and r.completed_at>=start_at and r.completed_at<tomorrow_at group by r.currency) q),'[]'::jsonb))
 into result from public.branches b join public.shops s on s.id=b.shop_id where b.id=branch;
 return result;
end $$;

-- Expose narrow invoker wrappers and keep private security-definer functions on nonexposed schema.
create function public.ops_owner_settings() returns jsonb language sql stable security invoker set search_path='' as $$ select private.ops_owner_settings() $$;
create function public.ops_set_zone(branch uuid,zone text) returns void language sql security invoker set search_path='' as $$ select private.ops_set_zone(branch,zone) $$;
create function public.ops_cashier_invite(branch uuid,email text) returns uuid language sql security invoker set search_path='' as $$ select private.ops_cashier_invite(branch,email) $$;
create function public.ops_cashier_join(code uuid) returns void language sql security invoker set search_path='' as $$ select private.ops_cashier_join(code) $$;
create function public.ops_cashier_branches() returns jsonb language sql stable security invoker set search_path='' as $$ select private.ops_cashier_branches() $$;
create function public.ops_cashier_data(branch uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select private.ops_cashier_data(branch) $$;
create function public.ops_owner_overview(branch uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select private.ops_owner_overview(branch) $$;
create function public.ops_device_create(branch uuid,label text) returns uuid language sql security invoker set search_path='' as $$ select private.ops_device_create(branch,label) $$;
create function public.ops_revoke(kind text,item uuid) returns void language sql security invoker set search_path='' as $$ select private.ops_revoke(kind,item) $$;
create function public.ops_device_pair(code uuid) returns uuid language sql security invoker set search_path='' as $$ select private.ops_device_pair(code) $$;
create function public.ops_device_data(access_key uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select private.ops_device_data(access_key) $$;

revoke all on function private.ops_manages_branch(uuid),private.ops_hash(uuid),private.ops_zone(uuid),private.ops_schedule(uuid) from public,anon,authenticated;
revoke all on function private.ops_owner_settings(),private.ops_set_zone(uuid,text),private.ops_cashier_invite(uuid,text),private.ops_cashier_join(uuid),private.ops_cashier_branches(),private.ops_cashier_data(uuid),private.ops_owner_overview(uuid),private.ops_device_create(uuid,text),private.ops_revoke(text,uuid),
 public.ops_owner_settings(),public.ops_set_zone(uuid,text),public.ops_cashier_invite(uuid,text),public.ops_cashier_join(uuid),public.ops_cashier_branches(),public.ops_cashier_data(uuid),public.ops_owner_overview(uuid),public.ops_device_create(uuid,text),public.ops_revoke(text,uuid)
 from public,anon,authenticated;
grant execute on function private.ops_owner_settings(),private.ops_set_zone(uuid,text),private.ops_cashier_invite(uuid,text),private.ops_cashier_join(uuid),private.ops_cashier_branches(),private.ops_cashier_data(uuid),private.ops_owner_overview(uuid),private.ops_device_create(uuid,text),private.ops_revoke(text,uuid),
 public.ops_owner_settings(),public.ops_set_zone(uuid,text),public.ops_cashier_invite(uuid,text),public.ops_cashier_join(uuid),public.ops_cashier_branches(),public.ops_cashier_data(uuid),public.ops_owner_overview(uuid),public.ops_device_create(uuid,text),public.ops_revoke(text,uuid)
 to authenticated;
revoke all on function private.ops_device_pair(uuid),private.ops_device_data(uuid),public.ops_device_pair(uuid),public.ops_device_data(uuid) from public,anon,authenticated;
grant execute on function private.ops_device_pair(uuid),private.ops_device_data(uuid),public.ops_device_pair(uuid),public.ops_device_data(uuid) to anon,authenticated;
