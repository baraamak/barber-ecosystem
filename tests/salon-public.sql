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
set local role anon;
do $$ begin
 if public.salon_page('8bd30000-0000-4000-8000-000000000001') is not null then raise exception 'default leaked';end if;
 if exists(select 1 from public.salon_directory('QR test')) then raise exception 'directory leaked';end if;
 if has_function_privilege('anon','public.salon_publish(uuid,text,boolean)','execute') then raise exception 'guest write';end if;
 if has_function_privilege('anon','public.salon_slots(uuid)','execute') then raise exception 'guest slots';end if;
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ begin
 if (select count(*) from public.salon_settings())<>1 then raise exception 'settings scope';end if;
 perform public.salon_publish('8bd30000-0000-4000-8000-000000000001','Welcome',true);
 begin
 perform public.salon_publish('8bd30000-0000-4000-8000-000000000002','Malicious',true);raise exception 'cross-shop publish allowed';
 exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
end $$;
reset role;
set local role anon;
select set_config('request.jwt.claim.sub','',true);
do $$ declare page jsonb;begin
 page:=public.salon_page('8bd30000-0000-4000-8000-000000000001');
 if page->>'description'<>'Welcome' or page is null then raise exception 'public page missing';end if;
 if jsonb_array_length(page->'branches')<>1 then raise exception 'inactive branch leak';end if;
 if jsonb_array_length(page->'branches'->0->'services')<>1 then raise exception 'inactive service leak';end if;
 if page::text like '%example.invalid%' or page::text like '%Customer%' or page::text like '%Hidden address%' then raise exception 'private leak';end if;
 if (select count(*) from public.salon_directory('Istanbul'))<>1 then raise exception 'search city';end if;
 if (select count(*) from public.salon_directory('Haircut'))<>1 then raise exception 'search service';end if;
 if public.salon_page('8bd30000-0000-4000-8000-000000000002') is not null then raise exception 'other page leaked';end if;
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
do $$ begin
 if exists(select 1 from public.salon_settings()) then raise exception 'customer settings leaked';end if;
 if (select count(*) from public.salon_slots('8bd30000-0000-4000-8000-000000000001'))<>1 then raise exception 'scoped slots';end if;
 if exists(select 1 from public.salon_slots('8bd30000-0000-4000-8000-000000000002')) then raise exception 'hidden page slots';end if;
 perform public.mobile_book('8bd60000-0000-4000-8000-000000000001');
 if (select count(*) from public.mobile_agenda())<>1 then raise exception 'booking regression';end if;
 if exists(select 1 from public.salon_slots('8bd30000-0000-4000-8000-000000000001')) then raise exception 'booked slot listed';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ begin
 perform public.salon_publish('8bd30000-0000-4000-8000-000000000001','Welcome',false);
 if public.salon_page('8bd30000-0000-4000-8000-000000000001') is not null then raise exception 'disabled page exposed';end if;
end $$;
reset role;
select 'PASS: opt-in, RLS, isolation, public fields, search, scoped booking and unpublish' result;
