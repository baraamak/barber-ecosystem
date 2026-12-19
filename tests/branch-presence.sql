-- Execute in an isolated transaction and ROLLBACK.
insert into auth.users (id,email) values
 ('8bd10000-0000-4000-8000-000000000001','beta11-owner@example.invalid'),
 ('8bd10000-0000-4000-8000-000000000002','beta11-customer@example.invalid'),
 ('8bd10000-0000-4000-8000-000000000003','beta11-barber@example.invalid'),
 ('8bd10000-0000-4000-8000-000000000004','beta11-other@example.invalid');
insert into public.profiles(id,display_name,account_type) values
 ('8bd10000-0000-4000-8000-000000000001','Owner','shop_owner'),
 ('8bd10000-0000-4000-8000-000000000002','Customer','customer'),
 ('8bd10000-0000-4000-8000-000000000003','Barber','barber'),
 ('8bd10000-0000-4000-8000-000000000004','Other','shop_owner') on conflict(id) do update set account_type=excluded.account_type,display_name=excluded.display_name;
insert into public.organizations(id,name,ownership_type,created_by) values
 ('8bd20000-0000-4000-8000-000000000001','Org A','individual','8bd10000-0000-4000-8000-000000000001'),
 ('8bd20000-0000-4000-8000-000000000002','Org B','individual','8bd10000-0000-4000-8000-000000000004');
insert into public.organization_members(organization_id,user_id,role) values
 ('8bd20000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000001','owner'),
 ('8bd20000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000004','owner') on conflict do nothing;
insert into public.shops(id,organization_id,name) values
 ('8bd30000-0000-4000-8000-000000000001','8bd20000-0000-4000-8000-000000000001','QR test Same'),
 ('8bd30000-0000-4000-8000-000000000002','8bd20000-0000-4000-8000-000000000002','QR test Same');
insert into public.branches(id,shop_id,name,city,address,is_active) values
 ('8bd40000-0000-4000-8000-000000000001','8bd30000-0000-4000-8000-000000000001','A','Istanbul','Public address',true),
 ('8bd40000-0000-4000-8000-000000000002','8bd30000-0000-4000-8000-000000000002','B','Damascus','Other address',true),
 ('8bd40000-0000-4000-8000-000000000003','8bd30000-0000-4000-8000-000000000001','Inactive','Istanbul','Hidden address',false);
insert into public.services(id,branch_id,name,duration_minutes,price,currency,is_active) values
 ('8bd50000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000001','Haircut',30,1000,'TRY',true),
 ('8bd50000-0000-4000-8000-000000000002','8bd40000-0000-4000-8000-000000000002','Haircut',30,800,'TRY',true),
 ('8bd50000-0000-4000-8000-000000000003','8bd40000-0000-4000-8000-000000000001','Hidden service',30,1000,'TRY',false);
insert into public.branch_barbers(branch_id,barber_user_id,is_active) values
 ('8bd40000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003',true),
 ('8bd40000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000003',true);
insert into public.offered_times(id,service_id,barber_id,starts_at) values
 ('8bd60000-0000-4000-8000-000000000001','8bd50000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003',now()+interval '1 day'),
 ('8bd60000-0000-4000-8000-000000000002','8bd50000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000003',now()+interval '2 days');
-- A: one close branch; B: an app listing outside radius; C: no coordinates, no slots.
insert into public.branches(id,shop_id,name,city,address,is_active)
values ('8bd40000-0000-4000-8000-000000000004','8bd30000-0000-4000-8000-000000000001','No-location','Istanbul','Address C',true);
update public.branches set latitude=41.02,longitude=28.98 where id='8bd40000-0000-4000-8000-000000000001';
update public.branches set latitude=33.51,longitude=36.29 where id='8bd40000-0000-4000-8000-000000000002';

set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ begin
 if (select count(*) from public.branch_presence_settings())<>2 then raise exception 'settings scope';end if;
 perform public.salon_publish('8bd30000-0000-4000-8000-000000000001','QR test',true);
 perform public.branch_presence_save('8bd40000-0000-4000-8000-000000000001','wait','Busy',25,60,41.02,28.98);
 perform public.branch_presence_save('8bd40000-0000-4000-8000-000000000004','unavailable','Closed today',null,240,null,null);
 begin perform public.branch_presence_save('8bd40000-0000-4000-8000-000000000002','walk_in',null,null,60,33.51,36.29);
 raise exception 'cross-shop write'; exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
 begin perform public.branch_presence_save('8bd40000-0000-4000-8000-000000000001','walk_in',null,25,60,41.02,28.98);
 raise exception 'invalid wait accepted'; exception when others then if sqlerrm<>'invalid_presence' then raise;end if;end;
 begin perform public.branch_presence_save('8bd40000-0000-4000-8000-000000000001','walk_in',null,null,60,100,28.98);
 raise exception 'invalid coordinate accepted'; exception when others then if sqlerrm<>'invalid_presence' then raise;end if;end;
end $$;
reset role;
set local role anon;
select set_config('request.jwt.claim.sub','',true);
do $$ declare r record;begin
 if (select count(*) from public.salon_nearby('QR test'))<>2 then raise exception 'guest visibility';end if;
 if exists(select 1 from public.salon_nearby() where branch_id='8bd40000-0000-4000-8000-000000000002') then raise exception 'guest unpublished leak';end if;
 select * into r from public.salon_nearby('QR test',41.021,28.981,5) limit 1;
 if r.branch_id<>'8bd40000-0000-4000-8000-000000000001' or r.state<>'wait' or r.note<>'Busy' or r.wait_minutes<>25 or not r.booking_available or r.distance_km>1 then raise exception 'distance/status/slots';end if;
 if not exists(select 1 from public.salon_nearby('QR test',41.021,28.981,5) where state='unavailable' and distance_km is null and booking_available=false) then raise exception 'unavailable disappeared';end if;
 if (select count(*) from public.salon_nearby('QR test',null,null,10,0,1))<>1 then raise exception 'pagination';end if;
 if has_function_privilege('anon','public.branch_presence_save(uuid,text,text,integer,integer,float8,float8)','execute') then raise exception 'anon write enabled';end if;
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
do $$ begin
 if (select count(*) from public.salon_nearby('QR test'))<>3 then raise exception 'app-only listing not shown';end if;
 if exists(select 1 from public.salon_nearby('QR test',41.021,28.981,5) where branch_id='8bd40000-0000-4000-8000-000000000002') then raise exception 'outside radius';end if;
 if exists(select 1 from public.branch_presence_settings()) then raise exception 'customer owner settings';end if;
 if (select count(*) from public.salon_scoped_slots('8bd30000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000001'))<>1 then raise exception 'branch scoped booking';end if;
 if exists(select 1 from public.salon_scoped_slots('8bd30000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000002')) then raise exception 'branch cross match';end if;
 if (select count(*) from public.salon_scoped_slots('8bd30000-0000-4000-8000-000000000002',null))<>1 then raise exception 'in-app salon slots';end if;
end $$;
reset role;
update public.branches set reception_expires_at=now()-interval '1 minute' where id='8bd40000-0000-4000-8000-000000000001';
set local role anon;
select set_config('request.jwt.claim.sub','',true);
do $$ begin
 if not exists(select 1 from public.salon_nearby() where branch_id='8bd40000-0000-4000-8000-000000000001' and state='unknown' and note is null and wait_minutes is null and booking_available=true) then raise exception 'stale status incorrectly shown';end if;
end $$;
reset role;
select 'PASS: visibility, nearby radius, distance order, unknown location, walk-in states, stale state, scope, permissions and paging' result;
