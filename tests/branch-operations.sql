-- Execute in an isolated transaction and ROLLBACK.
insert into auth.users (id,email) values
 ('8bd10000-0000-4000-8000-000000000001','beta11-owner@example.invalid'),
 ('8bd10000-0000-4000-8000-000000000002','beta11-customer@example.invalid'),
 ('8bd10000-0000-4000-8000-000000000003','beta11-barber@example.invalid'),
 ('8bd10000-0000-4000-8000-000000000004','beta11-other@example.invalid');
insert into auth.users(id,email,email_confirmed_at) values
 ('8bd10000-0000-4000-8000-000000000005','cashier@example.invalid',now()),
 ('8bd10000-0000-4000-8000-000000000006','wrong@example.invalid',now());
insert into public.profiles(id,display_name,account_type) values
 ('8bd10000-0000-4000-8000-000000000005','Cashier','cashier'),
 ('8bd10000-0000-4000-8000-000000000006','Wrong cashier','cashier');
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
 ('8bd30000-0000-4000-8000-000000000001','8bd20000-0000-4000-8000-000000000001','Operations test'),
 ('8bd30000-0000-4000-8000-000000000002','8bd20000-0000-4000-8000-000000000002','Operations test');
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

update public.shops set public_listing=true;
insert into public.customers(id,branch_id,user_id,display_name,phone) values
 ('8bd70000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000002','Private customer','555-secret'),
 ('8bd70000-0000-4000-8000-000000000002','8bd40000-0000-4000-8000-000000000002',null,'Other private customer','555-other');
insert into public.appointments(id,branch_id,customer_id,barber_user_id,service_id,starts_at,ends_at,status,price_at_booking,booking_currency) values
 ('8bd80000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000001','8bd70000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003','8bd50000-0000-4000-8000-000000000001',now()-interval '20 min',now()+interval '10 min','confirmed',1000,'TRY'),
 ('8bd80000-0000-4000-8000-000000000002','8bd40000-0000-4000-8000-000000000002','8bd70000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000003','8bd50000-0000-4000-8000-000000000002',now()+interval '2 hours',now()+interval '2 hours 30 min','confirmed',800,'TRY');
insert into private.checkout_receipts(appointment_id,shop_id,customer_user_id,currency,gross,discount,paid,qualifies,completed_at,completed_by) values
 ('8bd80000-0000-4000-8000-000000000001','8bd30000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000002','TRY',1000,200,800,true,now(),'8bd10000-0000-4000-8000-000000000003');
update public.appointments set status='completed' where id='8bd80000-0000-4000-8000-000000000001';
insert into public.offered_times(id,service_id,barber_id,starts_at) values
 ('8bd60000-0000-4000-8000-000000000001','8bd50000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003',now()+interval '1 hour'),
 ('8bd60000-0000-4000-8000-000000000002','8bd50000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003',now()+interval '2 hours'),
 ('8bd60000-0000-4000-8000-000000000003','8bd50000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000003',now()+interval '3 hours');
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ declare d jsonb;begin
 perform public.ops_set_zone('8bd40000-0000-4000-8000-000000000001','Europe/Istanbul');
 d:=public.ops_owner_overview('8bd40000-0000-4000-8000-000000000001');
 if (select count(*) from jsonb_array_elements(d->'events') e where e->>'state'='available')<>1 or d::text like '%Private customer%' then raise exception 'overlap/privacy %',d;end if;
 begin perform public.ops_owner_overview('8bd40000-0000-4000-8000-000000000002');raise exception 'cross branch owner';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
end $$;
select set_config('test.cashier_code',public.ops_cashier_invite('8bd40000-0000-4000-8000-000000000001','cashier@example.invalid')::text,true);
select set_config('test.pair_code',public.ops_device_create('8bd40000-0000-4000-8000-000000000001','Front tablet')::text,true);
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000006',true);
do $$ begin
 begin perform public.ops_cashier_join(current_setting('test.cashier_code')::uuid);raise exception 'wrong email joined';exception when others then if sqlerrm<>'invalid_invite' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000005',true);
do $$ declare d jsonb; updated int;begin
 if jsonb_array_length(public.ops_cashier_branches())<>0 then raise exception 'unauthorized branches';end if;
 perform public.ops_cashier_join(current_setting('test.cashier_code')::uuid);
 begin perform public.ops_cashier_join(current_setting('test.cashier_code')::uuid);raise exception 'invite replay';exception when others then if sqlerrm<>'invalid_invite' then raise;end if;end;
 d:=public.ops_cashier_data('8bd40000-0000-4000-8000-000000000001');
 if (d->'totals'->0->>'paid')::numeric<>800 or d::text not like '%Private customer%' or d::text like '%555-secret%' or d::text like '%Other private customer%' then raise exception 'cashier snapshot %',d;end if;
 if jsonb_array_length(public.ops_cashier_branches())<>1 then raise exception 'branch link';end if;
 begin perform public.ops_cashier_data('8bd40000-0000-4000-8000-000000000002');raise exception 'cashier cross branch';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
 begin perform public.ops_device_create('8bd40000-0000-4000-8000-000000000001','Unauthorized');raise exception 'cashier creates device';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
 update public.appointments set status='cancelled' where id='8bd80000-0000-4000-8000-000000000001';get diagnostics updated=row_count;
 if updated<>0 then raise exception 'cashier modified appointment';end if;
 begin insert into public.organizations(name,ownership_type,created_by) values('Forbidden','individual',auth.uid());raise exception 'cashier org creation';exception when insufficient_privilege then null;end;
end $$;
reset role;
set local role anon;
select set_config('request.jwt.claim.sub','',true);
select set_config('test.device_key',public.ops_device_pair(current_setting('test.pair_code')::uuid)::text,true);
do $$ declare d jsonb;begin
 d:=public.ops_device_data(current_setting('test.device_key')::uuid);
 if d is null or d::text like '%Private customer%' or d::text like '%paid%' or d->>'branch'<>'A' then raise exception 'device privacy/branch %',d;end if;
 begin perform public.ops_device_pair(current_setting('test.pair_code')::uuid);raise exception 'pair replay';exception when others then if sqlerrm<>'invalid_pairing' then raise;end if;end;
 if has_function_privilege('anon','public.ops_cashier_data(uuid)','execute') or has_function_privilege('anon','private.ops_schedule(uuid)','execute') then raise exception 'anon direct data';end if;
end $$;
reset role;set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
select public.ops_revoke('cashier',(public.ops_owner_settings()->'cashiers'->0->>'id')::uuid);
select public.ops_revoke('device',(public.ops_owner_settings()->'devices'->0->>'id')::uuid);
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000005',true);
do $$ begin
 if jsonb_array_length(public.ops_cashier_branches())<>0 then raise exception 'cashier revoke';end if;
 begin perform public.ops_cashier_data('8bd40000-0000-4000-8000-000000000001');raise exception 'revoked cashier read';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
end $$;
reset role;set local role anon;
select set_config('request.jwt.claim.sub','',true);
do $$ begin if public.ops_device_data(current_setting('test.device_key')::uuid) is not null then raise exception 'revoked device read';end if;end $$;
reset role;
select 'PASS: branch isolation, verified email invite, replay rejection, read-only cashier, actual receipt totals, private tablet schedule, available-slot conflict, revocation' result;
