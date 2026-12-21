-- Verified customer ratings, opt-in employment posts, geographic sponsored trials.
create table private.barber_ratings(
 appointment_id uuid primary key references public.appointments(id) on delete cascade,
 customer_id uuid not null references auth.users(id) on delete cascade,
 barber_id uuid not null references auth.users(id) on delete cascade,
 stars smallint not null check(stars between 1 and 5),
 comment text not null default '' check(length(comment)<=500),
 listed boolean not null default true,created_at timestamptz not null default now()
);
create index barber_ratings_barber_idx on private.barber_ratings(barber_id,created_at desc);
create table private.hiring_branch_locations(
 branch_id uuid primary key references public.branches(id) on delete cascade,
 country text not null check(length(country) between 2 and 100), province text not null check(length(province) between 1 and 100),
 city text not null check(length(city) between 1 and 100), district text not null default '' check(length(district)<=100)
);
create table private.hiring_posts(
 id uuid primary key default gen_random_uuid(), kind text not null check(kind in ('candidate','vacancy')),
 author uuid not null references auth.users(id) on delete cascade, branch_id uuid references public.branches(id) on delete cascade,
 title text not null check(length(title) between 2 and 100), description text not null check(length(description)<=1000),
 job_type text not null check(job_type in ('full_time','part_time','flexible')), experience int not null default 0 check(experience between 0 and 70),
 locations jsonb not null default '[]'::jsonb, active boolean not null default true, held boolean not null default false,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 check((kind='vacancy' and branch_id is not null) or (kind='candidate' and branch_id is null))
);
create unique index hiring_candidate_one on private.hiring_posts(author) where kind='candidate';
create index hiring_post_search_idx on private.hiring_posts(kind,active,updated_at desc);
create table private.hiring_interests(
 id uuid primary key default gen_random_uuid(),post_id uuid not null references private.hiring_posts(id) on delete cascade,
 sender uuid not null references auth.users(id) on delete cascade, branch_id uuid references public.branches(id) on delete cascade,
 message text not null check(length(message) between 2 and 600), response text not null default '' check(length(response)<=600),
 state text not null default 'pending' check(state in ('pending','accepted','declined','withdrawn')),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),unique(post_id,sender)
);
create index hiring_interests_sender_idx on private.hiring_interests(sender,created_at desc);
create table private.hiring_ad_policy(id boolean primary key default true check(id),daily_rate numeric check(daily_rate between .01 and 1000000 and daily_rate=round(daily_rate,2)),currency text not null default 'TRY' check(currency~'^[A-Z]{3}$'));
insert into private.hiring_ad_policy(id) values(true);
create table private.hiring_ads(
 id uuid primary key default gen_random_uuid(),post_id uuid not null references private.hiring_posts(id) on delete cascade,
 applicant uuid not null references auth.users(id) on delete cascade,targets jsonb not null,days int not null check(days between 1 and 30),
 currency text not null check(currency~'^[A-Z]{3}$'),quoted_total numeric check(quoted_total>=0),
 state text not null default 'awaiting_payment' check(state in ('awaiting_payment','active_trial','stopped')),
 starts_at timestamptz,ends_at timestamptz,created_at timestamptz not null default now()
);
create index hiring_ads_post_idx on private.hiring_ads(post_id,state,ends_at);
alter table private.barber_ratings enable row level security;
alter table private.hiring_branch_locations enable row level security;
alter table private.hiring_posts enable row level security;
alter table private.hiring_interests enable row level security;
alter table private.hiring_ad_policy enable row level security;
alter table private.hiring_ads enable row level security;
revoke all on private.barber_ratings,private.hiring_branch_locations,private.hiring_posts,private.hiring_interests,private.hiring_ad_policy,private.hiring_ads from public,anon,authenticated;
-- Helpers not directly callable. Names are case-insensitive, not geographic geocoding.
create function private.hiring_role() returns text language sql stable security definer set search_path='' as $$
 select p.account_type::text from public.profiles p join auth.users u on u.id=p.id where p.id=auth.uid() and u.email_confirmed_at is not null
$$;
create function private.hiring_norm(value text) returns text language sql immutable set search_path='' as $$select lower(btrim(coalesce(value,'')))$$;
create function private.hiring_locations(raw jsonb,required_full boolean default false) returns jsonb language plpgsql immutable set search_path='' as $$
declare x jsonb; c text; p text; t text; d text; result jsonb:='[]';
begin
 if raw is null or jsonb_typeof(raw)<>'array' or jsonb_array_length(raw) not between 1 and 20 then raise exception 'invalid_locations';end if;
 for x in select value from jsonb_array_elements(raw) loop
  c:=btrim(coalesce(x->>'country',''));p:=btrim(coalesce(x->>'province',''));t:=btrim(coalesce(x->>'city',''));d:=btrim(coalesce(x->>'district',''));
  if jsonb_typeof(x)<>'object' or length(c) not between 2 and 100 or length(p)>100 or length(t)>100 or length(d)>100 or (t<>'' and p='') or (d<>'' and t='') or (required_full and (p='' or t='')) then raise exception 'invalid_locations';end if;
  result:=result||jsonb_build_array(jsonb_build_object('country',c,'province',p,'city',t,'district',d));
 end loop;
 return result;
end $$;
create function private.hiring_branch_geo(target uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('country',coalesce(l.country,b.country,''),'province',coalesce(l.province,''),'city',coalesce(l.city,b.city,''),'district',coalesce(l.district,'')) from public.branches b left join private.hiring_branch_locations l on l.branch_id=b.id where b.id=target
$$;
-- All nonempty scope levels must be present and equal in the actual branch.
create function private.hiring_in_scope(actual jsonb,scope jsonb) returns boolean language sql immutable set search_path='' as $$
 select not exists(select 1 from unnest(array['country','province','city','district']) k where private.hiring_norm(scope->>k)<>'' and private.hiring_norm(actual->>k)<>private.hiring_norm(scope->>k))
$$;
-- Candidate preference can be broad; a selected filter must not contradict it.
create function private.hiring_intersects(a jsonb,b jsonb) returns boolean language sql immutable set search_path='' as $$
 select not exists(select 1 from unnest(array['country','province','city','district']) k where private.hiring_norm(a->>k)<>'' and private.hiring_norm(b->>k)<>'' and private.hiring_norm(a->>k)<>private.hiring_norm(b->>k))
$$;
create function private.hiring_post_visible(p private.hiring_posts) returns boolean language sql stable security definer set search_path='' as $$
 select p.active and not p.held and exists(select 1 from public.profiles u join auth.users a on a.id=u.id where u.id=p.author and a.email_confirmed_at is not null and u.account_type::text=case when p.kind='candidate' then 'barber' else 'shop_owner' end)
 and (p.kind='candidate' or exists(select 1 from public.branches b join public.shops s on s.id=b.shop_id join public.organization_members m on m.organization_id=s.organization_id where b.id=p.branch_id and b.is_active and m.user_id=p.author and m.role in ('owner','co_owner','organization_admin') and not exists(select 1 from private.platform_content_holds h where h.kind='shop' and h.target=s.id)))
$$;
create function private.hiring_manage_post(p private.hiring_posts) returns boolean language sql stable security definer set search_path='' as $$
 select case when p.kind='candidate' then private.hiring_role()='barber' and p.author=auth.uid() else private.hiring_role()='shop_owner' and private.ops_manages_branch(p.branch_id) end
$$;
create function private.rating_summary(barber uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('total',count(*),'average',round(avg(r.stars),1),'distribution',jsonb_build_array(count(*) filter(where r.stars=1),count(*) filter(where r.stars=2),count(*) filter(where r.stars=3),count(*) filter(where r.stars=4),count(*) filter(where r.stars=5))) from private.barber_ratings r where r.barber_id=barber and r.listed
$$;
create function private.barber_rating(action text,payload jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); role text:=private.hiring_role(); booking uuid; n int; note text; result jsonb;
begin
 if actor is null or role is null then raise exception 'not_authorized';end if;
 if action='customer_list' and role='customer' then
  select coalesce(jsonb_agg(to_jsonb(z) order by z.completed_at desc),'[]') into result from (
   select a.id appointment_id,p.display_name barber,s.name shop,v.name service,r.completed_at,br.stars,br.comment
   from private.checkout_receipts r join public.appointments a on a.id=r.appointment_id join public.profiles p on p.id=a.barber_user_id join public.shops s on s.id=r.shop_id join public.services v on v.id=a.service_id left join private.barber_ratings br on br.appointment_id=a.id
   where a.status='completed' and a.customer_booked and a.booked_user_id=actor and r.customer_user_id=actor and r.paid>0 order by r.completed_at desc limit 100) z;return result;
 elsif action='submit' and role='customer' then
  booking:=(payload->>'appointment')::uuid;n:=(payload->>'stars')::int;note:=btrim(coalesce(payload->>'comment',''));
  if n is null or n not between 1 and 5 or length(note)>500 then raise exception 'invalid_rating';end if;
  insert into private.barber_ratings(appointment_id,customer_id,barber_id,stars,comment)
   select a.id,actor,a.barber_user_id,n,note from public.appointments a join private.checkout_receipts r on r.appointment_id=a.id where a.id=booking and a.status='completed' and a.customer_booked and a.booked_user_id=actor and r.customer_user_id=actor and r.paid>0
   on conflict(appointment_id) do nothing;
  if not found then raise exception 'rating_unavailable';end if;return '{}'::jsonb;
 elsif action='barber_list' and role='barber' then
  return jsonb_build_object('summary',private.rating_summary(actor),'reviews',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select r.stars,r.comment,r.created_at,s.name shop from private.barber_ratings r join public.appointments a on a.id=r.appointment_id join public.branches b on b.id=a.branch_id join public.shops s on s.id=b.shop_id where r.barber_id=actor and r.listed order by r.created_at desc limit 100) z),'[]'));
 elsif action='admin_list' and private.is_platform_super_admin() then
  return coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select r.appointment_id,r.stars,r.comment,r.created_at,r.listed,p.display_name barber from private.barber_ratings r join public.profiles p on p.id=r.barber_id order by r.created_at desc limit 100) z),'[]');
 elsif action='admin_visibility' and private.is_platform_super_admin() then
  update private.barber_ratings r set listed=(payload->>'listed')::boolean where r.appointment_id=(payload->>'appointment')::uuid;
  if not found then raise exception 'not_found';end if;perform private.platform_log('rating_visibility',payload->>'appointment');return '{}'::jsonb;
 else raise exception 'not_authorized';end if;
end $$;
create function private.hiring(action text,payload jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); role text:=private.hiring_role(); admin boolean:=private.is_platform_super_admin(); item uuid; branch uuid; days int; amount numeric; curr text; locs jsonb; q jsonb; row private.hiring_posts%rowtype; ad private.hiring_ads%rowtype; interest private.hiring_interests%rowtype; result jsonb; off int; term text;
begin
 if actor is null or role is null then raise exception 'not_authorized';end if;
 if action='admin_settings' and admin then
  return jsonb_build_object('policy',(select to_jsonb(p) from private.hiring_ad_policy p),'ads',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select a.*,p.title,p.author,u.display_name barber from private.hiring_ads a join private.hiring_posts p on p.id=a.post_id join public.profiles u on u.id=p.author order by a.created_at desc limit 100) z),'[]'),'posts',coalesce((select jsonb_agg(to_jsonb(z) order by z.updated_at desc) from (select p.id,p.kind,p.title,p.active,p.held,p.updated_at,u.display_name author from private.hiring_posts p join public.profiles u on u.id=p.author order by p.updated_at desc limit 100) z),'[]'));
 elsif action='admin_policy' and admin then
  update private.hiring_ad_policy set daily_rate=(payload->>'daily_rate')::numeric,currency=upper(btrim(payload->>'currency'));
  perform private.platform_log('hiring_ad_policy','global');return '{}'::jsonb;
 elsif action='admin_hold' and admin then
  update private.hiring_posts p set held=(payload->>'held')::boolean,active=case when (payload->>'held')::boolean then false else p.active end where p.id=(payload->>'id')::uuid;
  if not found then raise exception 'not_found';end if;perform private.platform_log('hiring_hold',payload->>'id');return '{}'::jsonb;
 elsif action='admin_activate' and admin then
  update private.hiring_ads a set state='active_trial',starts_at=now(),ends_at=now()+make_interval(days=>a.days) where a.id=(payload->>'id')::uuid and a.state='awaiting_payment' and exists(select 1 from private.hiring_posts p where p.id=a.post_id and private.hiring_post_visible(p));
  if not found then raise exception 'invalid_campaign';end if;perform private.platform_log('hiring_trial_activate',payload->>'id');return '{}'::jsonb;
 elsif action='ad_stop' and (admin or role='barber') then
  update private.hiring_ads a set state='stopped' where a.id=(payload->>'id')::uuid and a.state in ('awaiting_payment','active_trial') and (admin or a.applicant=actor);
  if not found then raise exception 'not_found';end if;if admin then perform private.platform_log('hiring_ad_stop',payload->>'id');end if;return '{}'::jsonb;
 end if;
 if role not in ('barber','shop_owner') then raise exception 'not_authorized';end if;
 if action='settings' then
  return jsonb_build_object('branches',case when role='shop_owner' then coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'name',s.name||' / '||b.name,'location',private.hiring_branch_geo(b.id)) order by s.name,b.name) from public.branches b join public.shops s on s.id=b.shop_id where private.ops_manages_branch(b.id)),'[]') else '[]'::jsonb end,
   'posts',coalesce((select jsonb_agg(to_jsonb(p)||jsonb_build_object('locations',case when p.kind='vacancy' then jsonb_build_array(private.hiring_branch_geo(p.branch_id)) else p.locations end) order by p.updated_at desc) from private.hiring_posts p where private.hiring_manage_post(p)),'[]'),
   'ads',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select a.* from private.hiring_ads a where a.applicant=actor order by a.created_at desc limit 100) z),'[]'),
   'policy',(select to_jsonb(p) from private.hiring_ad_policy p),
   'interests',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (
     select i.id,i.post_id,i.message,i.response,i.state,i.created_at,i.sender=actor outgoing,p.title,sp.display_name sender_name,case when p.kind='candidate' then ap.display_name else s.name end recipient_name,coalesce(os.name,'') sender_shop
     from private.hiring_interests i join private.hiring_posts p on p.id=i.post_id join public.profiles sp on sp.id=i.sender join public.profiles ap on ap.id=p.author left join public.branches b on b.id=p.branch_id left join public.shops s on s.id=b.shop_id left join public.branches ob on ob.id=i.branch_id left join public.shops os on os.id=ob.shop_id where i.sender=actor or private.hiring_manage_post(p) order by i.created_at desc limit 100) z),'[]'));
 elsif action='branch_location' and role='shop_owner' then
  branch:=(payload->>'branch')::uuid;if not private.ops_manages_branch(branch) then raise exception 'not_authorized';end if;
  q:=private.hiring_locations(jsonb_build_array(payload->'location'),true)->0;
  insert into private.hiring_branch_locations(branch_id,country,province,city,district) values(branch,q->>'country',q->>'province',q->>'city',q->>'district')
  on conflict(branch_id) do update set country=excluded.country,province=excluded.province,city=excluded.city,district=excluded.district;
  return '{}'::jsonb;
 elsif action='save' then
  item:=nullif(payload->>'id','')::uuid;
  if role='shop_owner' then
   branch:=(payload->>'branch')::uuid;if not private.ops_manages_branch(branch) or not exists(select 1 from private.hiring_branch_locations l where l.branch_id=branch) then raise exception 'invalid_branch';end if;
   if exists(select 1 from public.branches b join private.platform_content_holds h on h.kind='shop' and h.target=b.shop_id where b.id=branch) then raise exception 'not_authorized';end if;
   locs:='[]';
  else
   branch:=null;locs:=private.hiring_locations(payload->'locations');if item is null then select p.id into item from private.hiring_posts p where p.kind='candidate' and p.author=actor;end if;
  end if;
  if item is null then
   if role='shop_owner' and (select count(*) from private.hiring_posts p where p.branch_id=branch)>=30 then raise exception 'post_limit';end if;
   insert into private.hiring_posts(kind,author,branch_id,title,description,job_type,experience,locations,active) values(case when role='barber' then 'candidate' else 'vacancy' end,actor,branch,btrim(payload->>'title'),btrim(coalesce(payload->>'description','')),payload->>'job_type',coalesce((payload->>'experience')::int,0),locs,coalesce((payload->>'active')::boolean,true)) returning id into item;
  else
   update private.hiring_posts p set title=btrim(payload->>'title'),description=btrim(coalesce(payload->>'description','')),job_type=payload->>'job_type',experience=coalesce((payload->>'experience')::int,0),locations=locs,active=coalesce((payload->>'active')::boolean,true),updated_at=now()
   where p.id=item and private.hiring_manage_post(p) and p.branch_id is not distinct from branch and not p.held;
   if not found then raise exception 'not_authorized';end if;
  end if;
  return jsonb_build_object('id',item);
 elsif action='close' then
  update private.hiring_posts p set active=false,updated_at=now() where p.id=(payload->>'id')::uuid and private.hiring_manage_post(p);if not found then raise exception 'not_found';end if;return '{}'::jsonb;
 elsif action='locations' then
  return coalesce((select jsonb_agg(z.loc) from (select distinct l.loc from private.hiring_posts p cross join lateral jsonb_array_elements(case when p.kind='vacancy' then jsonb_build_array(private.hiring_branch_geo(p.branch_id)) else p.locations end) l(loc) where p.kind=case when role='shop_owner' then 'candidate' else 'vacancy' end and private.hiring_post_visible(p) order by l.loc limit 1000) z),'[]');
 elsif action='search' then
  q:=jsonb_build_object('country',left(coalesce(payload->>'country',''),100),'province',left(coalesce(payload->>'province',''),100),'city',left(coalesce(payload->>'city',''),100),'district',left(coalesce(payload->>'district',''),100));
  off:=greatest(0,least(30000,coalesce((payload->>'offset')::int,0)));term:=private.hiring_norm(left(payload->>'search',120));
  with eligible as (
   select p.id,p.kind,p.title,p.description,p.job_type,p.experience,p.updated_at,u.display_name barber,s.name shop,b.name branch,
   case when p.kind='vacancy' then jsonb_build_array(private.hiring_branch_geo(p.branch_id)) else p.locations end locations,
   case when p.kind='candidate' then private.rating_summary(p.author) else null end rating,
   case when p.kind='vacancy' then private.hiring_in_scope(private.hiring_branch_geo(p.branch_id),q) else exists(select 1 from jsonb_array_elements(p.locations) l where private.hiring_intersects(l,q)) end organic,
   promo.targets sponsored_targets,promo.created_at sponsored_at,
   exists(select 1 from private.hiring_interests i where i.post_id=p.id and i.sender=actor) contacted
   from private.hiring_posts p join public.profiles u on u.id=p.author left join public.branches b on b.id=p.branch_id left join public.shops s on s.id=b.shop_id
   left join lateral (select a.targets,a.created_at from private.hiring_ads a where role='shop_owner' and a.post_id=p.id and a.state='active_trial' and a.starts_at<=now() and a.ends_at>now()
     and exists(select 1 from public.branches br cross join lateral jsonb_array_elements(a.targets) target where private.ops_manages_branch(br.id) and private.hiring_in_scope(private.hiring_branch_geo(br.id),target) and private.hiring_in_scope(private.hiring_branch_geo(br.id),q))
     order by a.created_at,a.id limit 1) promo on true
   where p.kind=case when role='shop_owner' then 'candidate' else 'vacancy' end and private.hiring_post_visible(p) and (term='' or strpos(lower(concat_ws(' ',p.title,p.description,u.display_name,s.name,b.name)),term)>0)
  ), top_ads as (select e.id from eligible e where e.sponsored_at is not null order by e.sponsored_at,e.id limit 3),
  results as(select e.*,exists(select 1 from top_ads t where t.id=e.id) sponsored from eligible e where e.organic or exists(select 1 from top_ads t where t.id=e.id))
  select coalesce(jsonb_agg(to_jsonb(z)-'organic'-'sponsored_at' order by z.sponsored desc,z.updated_at desc,z.id),'[]') into result from (
   select e.id,e.kind,e.title,e.description,e.job_type,e.experience,e.updated_at,case when e.kind='candidate' then e.barber else null end barber,e.shop,e.branch,e.locations,e.rating,e.contacted,e.sponsored,case when e.sponsored then e.sponsored_targets else null end sponsored_targets,e.organic,e.sponsored_at from results e order by e.sponsored desc,e.updated_at desc,e.id limit 30 offset off) z;
  return result;
 elsif action='interest_send' then
  item:=(payload->>'id')::uuid;select * into row from private.hiring_posts p where p.id=item and private.hiring_post_visible(p);
  if not found or row.author=actor or (role='barber' and row.kind<>'vacancy') or (role='shop_owner' and row.kind<>'candidate') then raise exception 'not_authorized';end if;
  if role='shop_owner' then branch:=(payload->>'branch')::uuid;if not private.ops_manages_branch(branch) then raise exception 'not_authorized';end if;else branch:=null;end if;
  if (select count(*) from private.hiring_interests i where i.sender=actor and i.created_at>=now()-interval '1 day')>=20 then raise exception 'interest_limit';end if;
  insert into private.hiring_interests(post_id,sender,branch_id,message) values(item,actor,branch,btrim(payload->>'message')) on conflict(post_id,sender) do nothing;
  if not found then raise exception 'already_contacted';end if;return '{}'::jsonb;
 elsif action='interest_reply' then
  item:=(payload->>'id')::uuid;select * into interest from private.hiring_interests i where i.id=item for update;
  if not found or interest.state<>'pending' then raise exception 'not_found';end if;
  select * into row from private.hiring_posts p where p.id=interest.post_id;
  if payload->>'state'='withdrawn' and interest.sender=actor then update private.hiring_interests set state='withdrawn',updated_at=now() where id=item;
  elsif payload->>'state' in ('accepted','declined') and private.hiring_manage_post(row) then update private.hiring_interests set state=payload->>'state',response=btrim(coalesce(payload->>'response','')),updated_at=now() where id=item;
  else raise exception 'not_authorized';end if;return '{}'::jsonb;
 elsif action='ad_request' and role='barber' then
  item:=(payload->>'id')::uuid;
  select * into row from private.hiring_posts p where p.id=item and p.author=actor and p.kind='candidate' and private.hiring_post_visible(p) for update;
  if not found then raise exception 'invalid_post';end if;
  if exists(select 1 from private.hiring_ads a where a.post_id=item and (a.state='awaiting_payment' or (a.state='active_trial' and a.ends_at>now()))) then raise exception 'campaign_exists';end if;
  days:=(payload->>'days')::int;if days not between 1 and 30 then raise exception 'invalid_duration';end if;locs:=private.hiring_locations(payload->'targets');
  select p.currency,p.daily_rate*days into curr,amount from private.hiring_ad_policy p where p.id;
  if amount is distinct from (payload->>'expected_total')::numeric or curr is distinct from payload->>'currency' then raise exception 'price_changed';end if;
  insert into private.hiring_ads(post_id,applicant,targets,days,currency,quoted_total) values(item,actor,locs,days,curr,amount) returning id into item;return jsonb_build_object('id',item);
 else raise exception 'not_authorized';end if;
end $$;
create function public.barber_rating(action text,payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select private.barber_rating(action,payload)$$;
create function public.hiring(action text,payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select private.hiring(action,payload)$$;
revoke all on function private.hiring_role(),private.hiring_norm(text),private.hiring_locations(jsonb,boolean),private.hiring_branch_geo(uuid),private.hiring_in_scope(jsonb,jsonb),private.hiring_intersects(jsonb,jsonb),private.hiring_post_visible(private.hiring_posts),private.hiring_manage_post(private.hiring_posts),private.rating_summary(uuid),private.barber_rating(text,jsonb),private.hiring(text,jsonb),public.barber_rating(text,jsonb),public.hiring(text,jsonb) from public,anon,authenticated;
grant execute on function private.barber_rating(text,jsonb),private.hiring(text,jsonb),public.barber_rating(text,jsonb),public.hiring(text,jsonb) to authenticated;
