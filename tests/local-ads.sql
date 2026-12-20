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

-- Four nearby distinct shops, another branch of first shop, one far shop.
insert into public.shops(id,organization_id,name,public_listing,public_page_enabled) values
 ('8bd30000-0000-4000-8000-000000000003','8bd20000-0000-4000-8000-000000000001','Ad test C',true,true),
 ('8bd30000-0000-4000-8000-000000000004','8bd20000-0000-4000-8000-000000000001','Ad test D',true,true),
 ('8bd30000-0000-4000-8000-000000000005','8bd20000-0000-4000-8000-000000000001','Ad test E',true,true);
insert into public.branches(id,shop_id,name,city,address,is_active,latitude,longitude) values
 ('8bd40000-0000-4000-8000-000000000004','8bd30000-0000-4000-8000-000000000001','Second','Istanbul','Ad test',true,41.022,28.982),
 ('8bd40000-0000-4000-8000-000000000005','8bd30000-0000-4000-8000-000000000003','C','Istanbul','Ad test',true,41.023,28.983),
 ('8bd40000-0000-4000-8000-000000000006','8bd30000-0000-4000-8000-000000000004','D','Istanbul','Ad test',true,41.024,28.984),
 ('8bd40000-0000-4000-8000-000000000007','8bd30000-0000-4000-8000-000000000005','E','Istanbul','Ad test',true,41.025,28.985);
update public.shops set public_listing=true,public_page_enabled=true where id in ('8bd30000-0000-4000-8000-000000000001','8bd30000-0000-4000-8000-000000000002');
update public.branches set latitude=41.02,longitude=28.98 where id='8bd40000-0000-4000-8000-000000000001';
update public.branches set latitude=33.51,longitude=36.29 where id='8bd40000-0000-4000-8000-000000000002';
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ declare b uuid; begin
 foreach b in array array['8bd40000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000004','8bd40000-0000-4000-8000-000000000005','8bd40000-0000-4000-8000-000000000006','8bd40000-0000-4000-8000-000000000007']::uuid[] loop
 perform public.local_ad_start(b,'placement',2,7);
 end loop;
 if jsonb_array_length(public.local_ad_settings()->'campaigns')<>5 then raise exception 'owner campaign scope';end if;
 begin perform public.local_ad_start('8bd40000-0000-4000-8000-000000000002','placement',2,7);
 raise exception 'cross-shop write';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
 begin perform public.local_ad_start('8bd40000-0000-4000-8000-000000000001','placement',2,7);
 raise exception 'duplicate campaign';exception when others then if sqlerrm<>'campaign_exists' then raise;end if;end;
 begin perform public.local_ad_start('8bd40000-0000-4000-8000-000000000003','placement',2,7);
 raise exception 'inactive branch accepted';exception when others then if sqlerrm<>'branch_not_ready' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000004',true);
select public.local_ad_start('8bd40000-0000-4000-8000-000000000002','placement',2,7);
reset role;
set local role anon;
select set_config('request.jwt.claim.sub','',true);
do $$ declare result jsonb; ad uuid; viewer uuid:='8bd80000-0000-4000-8000-000000000001';begin
 result:=public.local_ad_search('',41.02,28.98,2,viewer);
 if jsonb_array_length(result)<>3 or (select count(distinct j->>'shop_id') from jsonb_array_elements(result) j)<>3 then raise exception 'max three unique shops';end if;
 if exists(select 1 from jsonb_array_elements(result) j where (j->>'distance_km')::float8>2 or j->>'branch_id'='8bd40000-0000-4000-8000-000000000002') then raise exception 'geo';end if;
 if result<>public.local_ad_search('',41.02,28.98,2,viewer) then raise exception 'unstable rotation';end if;
 if public.local_ad_search('Nonmatching',41.02,28.98,2,viewer)<>'[]'::jsonb or public.local_ad_search('',null,null,2,viewer)<>'[]'::jsonb then raise exception 'search/GPS scope';end if;
 ad:=(result->0->>'campaign_id')::uuid;
 perform public.local_ad_click(ad,viewer);perform public.local_ad_click(ad,viewer);
 perform public.local_ad_click(ad,'8bd80000-0000-4000-8000-000000000002');
 if has_function_privilege('anon','public.local_ad_start(uuid,text,integer,integer)','execute') then raise exception 'anonymous write';end if;
 if has_table_privilege('anon','private.local_ad_daily_events','select') then raise exception 'private metrics leaked';end if;
end $$;
reset role;
do $$ begin
 if (select count(*) from private.local_ad_daily_events)<>3 or (select count(*) from private.local_ad_daily_events where clicked)<>1 then raise exception 'dedup metrics';end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
do $$ begin
 if jsonb_array_length(public.local_ad_settings()->'campaigns')<>0 then raise exception 'customer metrics scope';end if;
 begin perform public.local_ad_stop((public.local_ad_search('',41.02,28.98,2,'8bd80000-0000-4000-8000-000000000001')->0->>'campaign_id')::uuid);
 raise exception 'customer stop';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
end $$;
reset role;
update private.local_ads set stopped_at=now() where branch_id='8bd40000-0000-4000-8000-000000000001';
update private.local_ads set ends_at=now()-interval '1 second',starts_at=now()-interval '1 day' where branch_id='8bd40000-0000-4000-8000-000000000004';
update public.shops set public_page_enabled=false where id='8bd30000-0000-4000-8000-000000000003';
set local role anon;
select set_config('request.jwt.claim.sub','',true);
do $$ begin
 if jsonb_array_length(public.local_ad_search('',41.02,28.98,2,'8bd80000-0000-4000-8000-000000000001'))<>2 then raise exception 'stop/expiry/unpublish';end if;
 if (select count(*) from public.salon_nearby('',41.02,28.98,2))<>4 then raise exception 'organic listing regression';end if;
end $$;
reset role;

-- Promote only existing, enabled reward rules; never invent a discount.
insert into private.reward_programs(shop_id,currency,enabled,reward_kind,value,every_visits,valid_days,min_invoice)
values('8bd30000-0000-4000-8000-000000000001','TRY',true,'fixed',200,1,30,800);
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
select public.local_ad_start('8bd40000-0000-4000-8000-000000000001','rewards',1,1);
reset role;
set local role anon;
select set_config('request.jwt.claim.sub','',true);
do $$ declare result jsonb;begin
 result:=public.local_ad_search('QR test',41.02,28.98,2,'8bd80000-0000-4000-8000-000000000001');
 if jsonb_array_length(result)<>1 or (result->0->'promotion'->0->>'min_total')::numeric<>800 then raise exception 'reward terms not promoted';end if;
end $$;
reset role;
update private.reward_programs set enabled=false where shop_id='8bd30000-0000-4000-8000-000000000001';
set local role anon;
select set_config('request.jwt.claim.sub','',true);
do $$ begin
 if public.local_ad_search('QR test',41.02,28.98,2,'8bd80000-0000-4000-8000-000000000001')<>'[]'::jsonb then raise exception 'disabled reward ad shown';end if;
end $$;
reset role;
select 'PASS: local ads, eligibility, match, three unique salons, rotation, privacy, metrics, expiry and scope' result;
