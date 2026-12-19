-- Public pages are explicit opt-in, independent of the previous signed-in directory.
alter table public.shops add column if not exists public_page_enabled boolean not null default false;
create or replace function private.salon_settings()
returns table(id uuid, name text, description text, enabled boolean)
language sql stable security definer set search_path='' as $$
 select s.id,s.name,s.description,s.public_page_enabled and s.public_listing
 from public.shops s where private.can_reward_manage(s.id) order by s.name,s.id
$$;
create or replace function private.salon_publish(shop uuid, intro text, enabled boolean)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not private.can_reward_manage(shop) then raise exception 'not_authorized'; end if;
 if char_length(coalesce(intro,''))>600 or enabled is null then raise exception 'invalid_salon_settings'; end if;
 if enabled and not exists(select 1 from public.branches b where b.shop_id=shop and b.is_active) then raise exception 'active_branch_required'; end if;
 update public.shops s set description=nullif(trim(intro),''), public_page_enabled=enabled,
 public_listing=case when enabled then true else s.public_listing end where s.id=shop;
end $$;
-- Whitelist fields; never expose customers, staff contact details, accounts, or receipts.
create or replace function private.salon_directory(search text default '', max_results integer default 40)
returns table(id uuid, name text, description text, cities text[], branch_count bigint)
language sql stable security definer set search_path='' as $$
 select s.id,s.name,s.description,array_agg(distinct b.city order by b.city) filter(where b.city is not null),count(b.id)
 from public.shops s join public.branches b on b.shop_id=s.id and b.is_active
 where s.public_page_enabled and s.public_listing
 and (trim(coalesce(search,''))='' or exists(select 1 from public.branches q where q.shop_id=s.id and q.is_active and strpos(lower(concat_ws(' ',s.name,s.description,q.city,q.country,q.name)),lower(left(trim(search),120)))>0)
 or exists(select 1 from public.branches q join public.services v on v.branch_id=q.id where q.shop_id=s.id and q.is_active and v.is_active and strpos(lower(v.name),lower(left(trim(search),120)))>0))
 group by s.id,s.name,s.description order by s.name,s.id limit least(greatest(coalesce(max_results,40),1),100)
$$;
create or replace function private.salon_page(shop uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('id',s.id,'name',s.name,'description',s.description,
 'branches',(select coalesce(jsonb_agg(jsonb_build_object('name',b.name,'city',b.city,'country',b.country,'address',b.address,
 'services',(select coalesce(jsonb_agg(jsonb_build_object('name',v.name,'price',v.price,'currency',trim(v.currency),'duration',v.duration_minutes) order by v.name,v.id),'[]'::jsonb)
 from public.services v where v.branch_id=b.id and v.is_active)) order by b.is_primary desc,b.name,b.id),'[]'::jsonb) from public.branches b where b.shop_id=s.id and b.is_active),
 'rewards',(select coalesce(jsonb_agg(jsonb_build_object('currency',r.currency,'kind',r.reward_kind,'value',r.value,'visits',r.every_visits,'days',r.valid_days,'min_total',r.min_invoice,'service',v.name) order by r.currency),'[]'::jsonb)
 from private.reward_programs r left join public.services v on v.id=r.gift_service_id
 left join public.branches gb on gb.id=v.branch_id
 where r.shop_id=s.id and r.enabled
 and (r.reward_kind in ('fixed','percent') or (r.reward_kind='service' and v.is_active and gb.is_active and gb.shop_id=s.id)))) 
 from public.shops s where s.id=shop and s.public_page_enabled and s.public_listing
 and exists(select 1 from public.branches b where b.shop_id=s.id and b.is_active)
$$;
create or replace function private.salon_slots(salon uuid)
returns table(id uuid, starts_at timestamptz, shop text, branch text, city text, service text, barber text, price numeric,currency text)
language sql stable security definer set search_path='' as $$
 select o.* from private.mobile_open_times() o
 join public.offered_times t on t.id=o.id join public.services v on v.id=t.service_id
 join public.branches b on b.id=v.branch_id join public.shops s on s.id=b.shop_id
 where s.id=$1 and s.public_page_enabled and s.public_listing
 and exists(select 1 from public.profiles p where p.id=auth.uid() and p.account_type='customer')
 order by o.starts_at,o.id
$$;
create or replace function public.salon_settings() returns table(id uuid,name text,description text,enabled boolean)
language sql stable security invoker set search_path='' as $$select * from private.salon_settings()$$;
create or replace function public.salon_publish(shop uuid,intro text,enabled boolean) returns void
language sql security invoker set search_path='' as $$select private.salon_publish(shop,intro,enabled)$$;
create or replace function public.salon_directory(search text default '',max_results integer default 40) returns table(id uuid,name text,description text,cities text[],branch_count bigint)
language sql stable security invoker set search_path='' as $$select * from private.salon_directory(search,max_results)$$;
create or replace function public.salon_page(shop uuid) returns jsonb
language sql stable security invoker set search_path='' as $$select private.salon_page(shop)$$;
create or replace function public.salon_slots(salon uuid) returns table(id uuid,starts_at timestamptz,shop text,branch text,city text,service text,barber text,price numeric,currency text)
language sql stable security invoker set search_path='' as $$select * from private.salon_slots(salon)$$;
-- Explicit grants; definer functions are kept in non-exposed schema, and mutations check auth.uid().
revoke all on function private.salon_settings(),private.salon_publish(uuid,text,boolean),private.salon_directory(text,integer),private.salon_page(uuid),private.salon_slots(uuid) from public,anon,authenticated;
revoke all on function public.salon_settings(),public.salon_publish(uuid,text,boolean),public.salon_directory(text,integer),public.salon_page(uuid),public.salon_slots(uuid) from public,anon,authenticated;
grant usage on schema private to anon,authenticated;
grant execute on function private.salon_directory(text,integer),private.salon_page(uuid),public.salon_directory(text,integer),public.salon_page(uuid) to anon,authenticated;
grant execute on function private.salon_settings(),private.salon_publish(uuid,text,boolean),private.salon_slots(uuid),public.salon_settings(),public.salon_publish(uuid,text,boolean),public.salon_slots(uuid) to authenticated;
