-- Career extensions. Keep old hiring RPC backward-compatible.
create function private.career_compensation(raw jsonb) returns jsonb language plpgsql immutable set search_path='' as $$
declare mode text:=coalesce(raw->>'mode','negotiable'); currency text; period text; low numeric; high numeric; commission numeric;
begin
 if raw is not null and jsonb_typeof(raw)<>'object' then raise exception 'invalid_compensation';end if;
 if mode='negotiable' then return jsonb_build_object('mode','negotiable');end if;
 if mode not in ('fixed','commission','mixed') then raise exception 'invalid_compensation';end if;
 if mode in ('fixed','mixed') then
  currency:=upper(btrim(raw->>'currency'));period:=raw->>'period';low:=(raw->>'min')::numeric;high:=coalesce((raw->>'max')::numeric,low);
  if currency is null or currency!~'^[A-Z]{3}$' or period is null or period not in ('month','week','day') or low is null or low<0 or high<low or high>1000000000 or low<>round(low,2) or high<>round(high,2) then raise exception 'invalid_compensation';end if;
 end if;
 if mode in ('commission','mixed') then
  commission:=(raw->>'commission')::numeric;if commission is null or commission<0 or commission>100 or commission<>round(commission,2) then raise exception 'invalid_compensation';end if;
 end if;
 return jsonb_build_object('mode',mode,'currency',currency,'period',period,'min',low,'max',high,'commission',commission);
end $$;
alter table private.hiring_posts add column compensation jsonb not null default '{"mode":"negotiable"}'::jsonb;
create table private.career_profiles(
 barber_id uuid primary key references auth.users(id) on delete cascade,
 headline text not null default '' check(length(headline)<=120),
 skills text not null default '' check(length(skills)<=800),
 languages text not null default '' check(length(languages)<=300),
 work_history text not null default '' check(length(work_history)<=1500),
 certificates text not null default '' check(length(certificates)<=1000),
 shared boolean not null default false, held boolean not null default false,
 updated_at timestamptz not null default now()
);
create table private.career_photos(
 id uuid primary key default gen_random_uuid(), barber_id uuid not null references private.career_profiles(barber_id) on delete cascade,
 caption text not null default '' check(length(caption)<=140),
 image_data text not null check(length(image_data)<=105000 and image_data~'^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$'),
 created_at timestamptz not null default now()
);
create index career_photos_barber_idx on private.career_photos(barber_id,created_at);
create table private.career_alert_settings(
 barber_id uuid primary key references auth.users(id) on delete cascade,
 enabled boolean not null default false, locations jsonb not null default '[]',
 job_type text not null default 'any' check(job_type in ('any','full_time','part_time','flexible')),
 experience int not null default 0 check(experience between 0 and 70),
 search text not null default '' check(length(search)<=120),
 seen_at timestamptz not null default now()
);
create table private.career_courses(
 id uuid primary key default gen_random_uuid(), author uuid not null references auth.users(id) on delete cascade,
 branch_id uuid not null references public.branches(id) on delete cascade,
 title text not null check(length(title) between 2 and 120), description text not null check(length(description)<=1500),
 starts_at timestamptz not null, ends_at timestamptz not null check(ends_at>starts_at),
 seats int not null check(seats between 1 and 500),
 fee numeric not null default 0 check(fee between 0 and 1000000 and fee=round(fee,2)),
 currency text not null default 'TRY' check(currency~'^[A-Z]{3}$'),
 active boolean not null default true, held boolean not null default false, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index career_courses_branch_idx on private.career_courses(branch_id,starts_at);
create index career_courses_search_idx on private.career_courses(active,starts_at);
create table private.career_course_requests(
 id uuid primary key default gen_random_uuid(),
 course_id uuid not null references private.career_courses(id) on delete cascade,
 barber_id uuid not null references auth.users(id) on delete cascade,
 note text not null default '' check(length(note)<=500),
 state text not null default 'pending' check(state in ('pending','accepted','declined','withdrawn')),
 created_at timestamptz not null default now(),updated_at timestamptz not null default now(),unique(course_id,barber_id)
);
create index career_course_requests_barber_idx on private.career_course_requests(barber_id);
alter table private.career_profiles enable row level security;
alter table private.career_photos enable row level security;
alter table private.career_alert_settings enable row level security;
alter table private.career_courses enable row level security;
alter table private.career_course_requests enable row level security;
revoke all on private.career_profiles,private.career_photos,private.career_alert_settings,private.career_courses,private.career_course_requests from public,anon,authenticated;
create function private.career_course_visible(c private.career_courses) returns boolean language sql stable security definer set search_path='' as $$
 select c.active and not c.held and c.starts_at>now() and exists(select 1 from public.branches b join public.shops s on s.id=b.shop_id join public.organization_members m on m.organization_id=s.organization_id join public.profiles p on p.id=m.user_id join auth.users a on a.id=p.id
 where b.id=c.branch_id and b.is_active and m.user_id=c.author and m.role in ('owner','co_owner','organization_admin') and p.account_type::text='shop_owner' and a.email_confirmed_at is not null and not exists(select 1 from private.platform_content_holds h where h.kind='shop' and h.target=s.id))
$$;
create function private.career_profile_detail(target uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('profile',to_jsonb(p)-'barber_id','photos',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at,z.id) from (select f.id,f.caption,f.image_data,f.created_at from private.career_photos f where f.barber_id=target order by f.created_at,f.id limit 8) z),'[]'))
 from private.career_profiles p where p.barber_id=target
$$;
create function private.career(action text,payload jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); role text:=private.hiring_role(); admin boolean:=private.is_platform_super_admin();
 item uuid; target uuid; branch uuid; post private.hiring_posts%rowtype; cr private.career_courses%rowtype; req private.career_course_requests%rowtype;
 prefs private.career_alert_settings%rowtype; locs jsonb; q jsonb; term text; off int; result jsonb; jpeg text; bytes bytea; start_time timestamptz; end_time timestamptz; capacity int; v_state text;
begin
 if actor is null or role is null then raise exception 'not_authorized';end if;
 if action='admin_list' and admin then
  return jsonb_build_object('profiles',coalesce((select jsonb_agg(to_jsonb(z) order by z.updated_at desc) from (select p.barber_id id,p.headline,p.shared,p.held,p.updated_at,u.display_name name,(select count(*) from private.career_photos f where f.barber_id=p.barber_id) photo_count from private.career_profiles p join public.profiles u on u.id=p.barber_id order by p.updated_at desc limit 100) z),'[]'),
  'courses',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select c.id,c.title,c.active,c.held,c.starts_at,c.created_at,s.name shop,b.name branch from private.career_courses c join public.branches b on b.id=c.branch_id join public.shops s on s.id=b.shop_id order by c.created_at desc limit 100) z),'[]'));
 elsif action='admin_profile' and admin then
  return coalesce(private.career_profile_detail((payload->>'id')::uuid),'{}');
 elsif action='admin_profile_hold' and admin then
  update private.career_profiles p set held=(payload->>'held')::boolean,shared=case when (payload->>'held')::boolean then false else p.shared end,updated_at=now() where p.barber_id=(payload->>'id')::uuid;
  if not found then raise exception 'not_found';end if;perform private.platform_log('career_profile_hold',payload->>'id');return '{}';
 elsif action='admin_course_hold' and admin then
  update private.career_courses c set held=(payload->>'held')::boolean,active=case when (payload->>'held')::boolean then false else c.active end,updated_at=now() where c.id=(payload->>'id')::uuid;
  if not found then raise exception 'not_found';end if;perform private.platform_log('career_course_hold',payload->>'id');return '{}';
 end if;
 if role not in ('barber','shop_owner') then raise exception 'not_authorized';end if;
 if action='profile_get' and role='barber' then
  return coalesce(private.career_profile_detail(actor),jsonb_build_object('profile',null,'photos','[]'::jsonb));
 elsif action='profile_save' and role='barber' then
  insert into private.career_profiles(barber_id,headline,skills,languages,work_history,certificates,shared)
  values(actor,btrim(coalesce(payload->>'headline','')),btrim(coalesce(payload->>'skills','')),btrim(coalesce(payload->>'languages','')),btrim(coalesce(payload->>'work_history','')),btrim(coalesce(payload->>'certificates','')),coalesce((payload->>'shared')::boolean,false))
  on conflict(barber_id) do update set headline=excluded.headline,skills=excluded.skills,languages=excluded.languages,work_history=excluded.work_history,certificates=excluded.certificates,shared=case when private.career_profiles.held then false else excluded.shared end,updated_at=now();
  return '{}';
 elsif action='photo_add' and role='barber' then
  -- Lock profile row so parallel uploads cannot exceed quota.
  perform 1 from private.career_profiles p where p.barber_id=actor for update;
  if not found then raise exception 'save_profile_first';end if;
  if (select count(*) from private.career_photos f where f.barber_id=actor)>=8 then raise exception 'photo_limit';end if;
  jpeg:=payload->>'image_data';
  if jpeg is null or length(jpeg)>105000 or jpeg!~'^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$' then raise exception 'invalid_photo';end if;
  bytes:=decode(substring(jpeg from 24),'base64');
  if octet_length(bytes)<100 or substring(bytes from 1 for 3)<>decode('ffd8ff','hex') or substring(bytes from octet_length(bytes)-1 for 2)<>decode('ffd9','hex') then raise exception 'invalid_photo';end if;
  insert into private.career_photos(barber_id,caption,image_data) values(actor,btrim(coalesce(payload->>'caption','')),jpeg);return '{}';
 elsif action='photo_delete' and role='barber' then
  delete from private.career_photos f where f.id=(payload->>'id')::uuid and f.barber_id=actor;if not found then raise exception 'not_found';end if;return '{}';
 elsif action='candidate_detail' and role='shop_owner' then
  select * into post from private.hiring_posts p where p.id=(payload->>'post')::uuid and p.kind='candidate' and private.hiring_post_visible(p);
  if not found then raise exception 'not_found';end if;
  select private.career_profile_detail(p.barber_id) into result from private.career_profiles p where p.barber_id=post.author and p.shared and not p.held;
  return coalesce(result,jsonb_build_object('profile',null,'photos','[]'::jsonb));
 elsif action='alert_settings' and role='barber' then
  select * into prefs from private.career_alert_settings a where a.barber_id=actor;
  if not found then
   return jsonb_build_object('enabled',false,'locations',coalesce((select p.locations from private.hiring_posts p where p.author=actor and p.kind='candidate'),'[]'),'job_type','any','experience',coalesce((select p.experience from private.hiring_posts p where p.author=actor and p.kind='candidate'),0),'search','');
  end if;return to_jsonb(prefs)-'barber_id';
 elsif action='alert_save' and role='barber' then
  locs:=case when coalesce((payload->>'enabled')::boolean,false) then private.hiring_locations(payload->'locations') else '[]'::jsonb end;
  insert into private.career_alert_settings(barber_id,enabled,locations,job_type,experience,search,seen_at)
  values(actor,coalesce((payload->>'enabled')::boolean,false),locs,coalesce(payload->>'job_type','any'),coalesce((payload->>'experience')::int,0),btrim(coalesce(payload->>'search','')),now())
  on conflict(barber_id) do update set enabled=excluded.enabled,locations=excluded.locations,job_type=excluded.job_type,experience=excluded.experience,search=excluded.search,seen_at=case when private.career_alert_settings.enabled and excluded.enabled then private.career_alert_settings.seen_at else now() end;return '{}';
 elsif action='alert_list' and role='barber' then
  select * into prefs from private.career_alert_settings a where a.barber_id=actor and a.enabled;
  if not found then return jsonb_build_object('unread',0,'matches','[]'::jsonb);end if;
  with matches as (
   select p.id,p.title,s.name shop,b.name branch,p.job_type,p.experience,p.compensation,private.hiring_branch_geo(p.branch_id) location,p.created_at,(p.created_at>prefs.seen_at) unread
   from private.hiring_posts p join public.branches b on b.id=p.branch_id join public.shops s on s.id=b.shop_id
   where p.kind='vacancy' and private.hiring_post_visible(p) and p.experience<=prefs.experience and (prefs.job_type='any' or p.job_type=prefs.job_type)
   and exists(select 1 from jsonb_array_elements(prefs.locations) l where private.hiring_in_scope(private.hiring_branch_geo(p.branch_id),l))
   and (prefs.search='' or strpos(lower(concat_ws(' ',p.title,p.description,s.name)),lower(prefs.search))>0))
  select jsonb_build_object('unread',count(*) filter(where m.unread),'matches',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc,z.id) from (select * from matches order by created_at desc,id limit 50) z),'[]')) into result from matches m;return result;
 elsif action='alert_seen' and role='barber' then
  update private.career_alert_settings a set seen_at=now() where a.barber_id=actor and a.enabled;return '{}';
 elsif action='course_settings' then
  return jsonb_build_object('branches',case when role='shop_owner' then coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'name',s.name||' / '||b.name,'location',private.hiring_branch_geo(b.id)) order by s.name,b.name) from public.branches b join public.shops s on s.id=b.shop_id where private.ops_manages_branch(b.id)),'[]') else '[]'::jsonb end,
   'courses',case when role='shop_owner' then coalesce((select jsonb_agg(to_jsonb(z) order by z.starts_at desc) from (select c.*,private.hiring_branch_geo(c.branch_id) location,(select count(*) from private.career_course_requests r where r.course_id=c.id and r.state='accepted') accepted from private.career_courses c where private.ops_manages_branch(c.branch_id) order by c.starts_at desc limit 100) z),'[]') else '[]'::jsonb end,
   'requests',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select r.id,r.course_id,r.note,r.state,r.created_at,c.title,c.starts_at,c.seats,c.held,c.active,p.display_name barber,s.name shop,b.name branch from private.career_course_requests r join private.career_courses c on c.id=r.course_id join public.profiles p on p.id=r.barber_id join public.branches b on b.id=c.branch_id join public.shops s on s.id=b.shop_id where (role='barber' and r.barber_id=actor) or (role='shop_owner' and private.ops_manages_branch(c.branch_id)) order by r.created_at desc limit 200) z),'[]'));
 elsif action='course_search' and role='barber' then
  q:=jsonb_build_object('country',left(coalesce(payload->>'country',''),100),'province',left(coalesce(payload->>'province',''),100),'city',left(coalesce(payload->>'city',''),100),'district',left(coalesce(payload->>'district',''),100));term:=private.hiring_norm(left(payload->>'search',120));off:=greatest(0,least(30000,coalesce((payload->>'offset')::int,0)));
  return coalesce((select jsonb_agg(to_jsonb(z) order by z.starts_at,z.id) from (select c.id,c.title,c.description,c.starts_at,c.ends_at,c.seats,c.fee,c.currency,s.name shop,b.name branch,private.hiring_branch_geo(c.branch_id) location,
  greatest(0,c.seats-(select count(*) from private.career_course_requests r where r.course_id=c.id and r.state='accepted')) available,
  (select r.state from private.career_course_requests r where r.course_id=c.id and r.barber_id=actor) request_state from private.career_courses c join public.branches b on b.id=c.branch_id join public.shops s on s.id=b.shop_id where private.career_course_visible(c) and private.hiring_in_scope(private.hiring_branch_geo(c.branch_id),q) and (term='' or strpos(lower(concat_ws(' ',c.title,c.description,s.name)),term)>0) order by c.starts_at,c.id limit 30 offset off) z),'[]');
 elsif action='course_save' and role='shop_owner' then
  item:=nullif(payload->>'id','')::uuid;branch:=(payload->>'branch')::uuid;
  if not private.ops_manages_branch(branch) or not exists(select 1 from private.hiring_branch_locations l where l.branch_id=branch) or exists(select 1 from public.branches b join private.platform_content_holds h on h.kind='shop' and h.target=b.shop_id where b.id=branch) then raise exception 'invalid_branch';end if;
  start_time:=(payload->>'starts_at')::timestamptz;end_time:=(payload->>'ends_at')::timestamptz;capacity:=(payload->>'seats')::int;
  if start_time is null or end_time is null or start_time<=now() or start_time>now()+interval '2 years' or end_time<=start_time or end_time>start_time+interval '90 days' or capacity is null or capacity not between 1 and 500 then raise exception 'invalid_course';end if;
  if item is null then
   if (select count(*) from private.career_courses c where c.branch_id=branch and c.ends_at>now())>=50 then raise exception 'course_limit';end if;
   insert into private.career_courses(author,branch_id,title,description,starts_at,ends_at,seats,fee,currency,active) values(actor,branch,btrim(payload->>'title'),btrim(coalesce(payload->>'description','')),start_time,end_time,capacity,coalesce((payload->>'fee')::numeric,0),upper(btrim(coalesce(payload->>'currency','TRY'))),coalesce((payload->>'active')::boolean,true)) returning id into item;
  else
   select * into cr from private.career_courses c where c.id=item and c.branch_id=branch and not c.held for update;if not found then raise exception 'not_found';end if;
   if (select count(*) from private.career_course_requests r where r.course_id=item and r.state='accepted')>capacity then raise exception 'seats_below_accepted';end if;
   -- Do not silently change event dates, pricing or identity after anyone has been accepted.
   if exists(select 1 from private.career_course_requests r where r.course_id=item and r.state='accepted') and (start_time<>cr.starts_at or end_time<>cr.ends_at or coalesce((payload->>'fee')::numeric,0)<>cr.fee or upper(btrim(coalesce(payload->>'currency','TRY')))<>cr.currency or btrim(payload->>'title')<>cr.title) then raise exception 'course_has_participants';end if;
   update private.career_courses c set title=btrim(payload->>'title'),description=btrim(coalesce(payload->>'description','')),starts_at=start_time,ends_at=end_time,seats=capacity,fee=coalesce((payload->>'fee')::numeric,0),currency=upper(btrim(coalesce(payload->>'currency','TRY'))),active=coalesce((payload->>'active')::boolean,true),updated_at=now() where c.id=item;
  end if;return jsonb_build_object('id',item);
 elsif action='course_close' and role='shop_owner' then
  update private.career_courses c set active=false,updated_at=now() where c.id=(payload->>'id')::uuid and private.ops_manages_branch(c.branch_id);if not found then raise exception 'not_found';end if;return '{}';
 elsif action='course_apply' and role='barber' then
  item:=(payload->>'id')::uuid;select * into cr from private.career_courses c where c.id=item and private.career_course_visible(c) for update;if not found then raise exception 'not_found';end if;
  if (select count(*) from private.career_course_requests r where r.course_id=item and r.state='accepted')>=cr.seats then raise exception 'course_full';end if;
  if (select count(*) from private.career_course_requests r where r.barber_id=actor and r.created_at>now()-interval '1 day')>=20 then raise exception 'interest_limit';end if;
  insert into private.career_course_requests(course_id,barber_id,note) values(item,actor,btrim(coalesce(payload->>'note',''))) on conflict(course_id,barber_id) do nothing;if not found then raise exception 'already_contacted';end if;return '{}';
 elsif action='course_reply' then
  item:=(payload->>'id')::uuid;v_state:=payload->>'state';select * into req from private.career_course_requests r where r.id=item;
  if not found then raise exception 'not_found';end if;
  -- Consistent lock order: course then request.
  select * into cr from private.career_courses c where c.id=req.course_id for update;
  select * into req from private.career_course_requests r where r.id=item for update;
  if cr.starts_at<=now() then raise exception 'course_started';end if;
  if role='barber' and req.barber_id=actor and v_state='withdrawn' and req.state in ('pending','accepted') then
   update private.career_course_requests r set state='withdrawn',updated_at=now() where r.id=item;
  elsif role='shop_owner' and private.ops_manages_branch(cr.branch_id) and req.state='pending' and v_state in ('accepted','declined') then
   if v_state='accepted' and (not private.career_course_visible(cr) or (select count(*) from private.career_course_requests r where r.course_id=cr.id and r.state='accepted')>=cr.seats) then raise exception 'course_full';end if;
   update private.career_course_requests r set state=v_state,updated_at=now() where r.id=item;
  else raise exception 'not_authorized';end if;return '{}';
 else raise exception 'not_authorized';end if;
end $$;
create function public.career(action text,payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select private.career(action,payload)$$;
revoke all on function private.career_compensation(jsonb),private.career_course_visible(private.career_courses),private.career_profile_detail(uuid),private.career(text,jsonb),public.career(text,jsonb) from public,anon,authenticated;
grant execute on function private.career(text,jsonb),public.career(text,jsonb) to authenticated;

create or replace function private.hiring(action text,payload jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
   insert into private.hiring_posts(kind,author,branch_id,title,description,job_type,experience,locations,active,compensation) values(case when role='barber' then 'candidate' else 'vacancy' end,actor,branch,btrim(payload->>'title'),btrim(coalesce(payload->>'description','')),payload->>'job_type',coalesce((payload->>'experience')::int,0),locs,coalesce((payload->>'active')::boolean,true),private.career_compensation(payload->'compensation')) returning id into item;
  else
   update private.hiring_posts p set title=btrim(payload->>'title'),description=btrim(coalesce(payload->>'description','')),job_type=payload->>'job_type',experience=coalesce((payload->>'experience')::int,0),locations=locs,active=coalesce((payload->>'active')::boolean,true),compensation=case when payload ? 'compensation' then private.career_compensation(payload->'compensation') else p.compensation end,updated_at=now()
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
   select p.id,p.kind,p.title,p.description,p.job_type,p.experience,p.compensation,p.updated_at,u.display_name barber,s.name shop,b.name branch,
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
   select e.id,e.kind,e.title,e.description,e.job_type,e.experience,e.compensation,e.updated_at,case when e.kind='candidate' then e.barber else null end barber,e.shop,e.branch,e.locations,e.rating,e.contacted,e.sponsored,case when e.sponsored then e.sponsored_targets else null end sponsored_targets,e.organic,e.sponsored_at from results e order by e.sponsored desc,e.updated_at desc,e.id limit 30 offset off) z;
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
