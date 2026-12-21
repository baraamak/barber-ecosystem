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
update auth.users set email_confirmed_at=now() where id in ('8bd10000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000003','8bd10000-0000-4000-8000-000000000004');
insert into auth.users(id,email,email_confirmed_at) values('8bd10000-0000-4000-8000-000000000009','outside-walkin@example.invalid',now());
insert into public.profiles(id,display_name,account_type) values('8bd10000-0000-4000-8000-000000000009','Outside','customer');
insert into public.services(id,branch_id,name,duration_minutes,price,currency,is_active) values('8bd50000-0000-4000-8000-000000000009','8bd40000-0000-4000-8000-000000000001','Massage',15,200,'TRY',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
select public.salon_publish('8bd30000-0000-4000-8000-000000000001','Welcome',true);
select public.reward_save_v2('8bd30000-0000-4000-8000-000000000001','TRY',true,'fixed',200,1,30,800,null);
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
do $$begin
 if public.walkin_options('8bd30000-0000-4000-8000-000000000002') is not null then raise exception 'unpublished available';end if;
 if jsonb_array_length(public.walkin_options('8bd30000-0000-4000-8000-000000000001')->'branches')<>1 then raise exception 'invalid branches';end if;
 begin perform public.walkin_create('8bd30000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000002','8bd50000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000003');raise exception 'foreign branch allowed';exception when others then if sqlerrm<>'visit_unavailable' then raise;end if;end;
end $$;
select set_config('test.walkin',public.walkin_create('8bd30000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000001','8bd50000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003')::text,true);
do $$ begin
 if public.walkin_list()->0->>'state'<>'open' then raise exception 'missing customer visit';end if;
 begin perform public.walkin_create('8bd30000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000001','8bd50000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003');raise exception 'duplicate open';exception when others then if sqlerrm<>'active_booking' then raise;end if;end;
 begin perform public.checkout_complete_v2(current_setting('test.walkin')::uuid,array[]::uuid[],false,1000,0,null,0);raise exception 'customer completed directly';exception when others then if sqlerrm<>'forbidden' then raise;end if;end;
 if has_function_privilege('authenticated','private.checkout_commit_internal_v2(uuid,uuid[],boolean,numeric,numeric,uuid,numeric,uuid)','execute') then raise exception 'internal commit exposed';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
do $$ declare q jsonb; r jsonb; id uuid:=current_setting('test.walkin')::uuid;begin
 if not exists(select 1 from public.mobile_agenda() where mobile_agenda.id=current_setting('test.walkin')::uuid) then raise exception 'missing barber appointment';end if;
 q:=public.checkout_quote_v2(id,array[]::uuid[],false);
 if q->>'walkin'<>'true' then raise exception 'missing QR marker';end if;
 begin perform public.checkout_complete_v2(id,array[]::uuid[],false,1,0,null,0);raise exception 'forged fee allowed';exception when others then if sqlerrm<>'checkout_quote_changed' then raise;end if;end;
 r:=public.checkout_complete_v2(id,array[]::uuid[],false,1000,0,null,0);
 if r->>'awaiting_customer'<>'true' then raise exception 'not staged';end if;
end $$;
reset role;
do $$begin if exists(select 1 from private.checkout_receipts where appointment_id=current_setting('test.walkin')::uuid) or exists(select 1 from private.reward_credits where source_appointment_id=current_setting('test.walkin')::uuid) then raise exception 'premature award or receipt';end if;end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
select set_config('test.token',public.walkin_list()->0->>'token',true);
do $$begin
 if (public.walkin_list()->0->'invoice'->>'due')::numeric<>1000 then raise exception 'bad invoice';end if;
 if public.walkin_confirm(current_setting('test.walkin')::uuid,current_setting('test.token')::uuid,false)->>'declined'<>'true' then raise exception 'decline failed';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
select public.checkout_complete_v2(current_setting('test.walkin')::uuid,array[]::uuid[],false,1000,0,null,0);
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
select set_config('test.new_token',public.walkin_list()->0->>'token',true);
do $$begin
 begin perform public.walkin_confirm(current_setting('test.walkin')::uuid,current_setting('test.token')::uuid,true);raise exception 'stale token accepted';exception when others then if sqlerrm<>'invoice_changed' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000009',true);
do $$ begin
 if jsonb_array_length(public.walkin_list())<>0 then raise exception 'visit privacy leak';end if;
 begin perform public.walkin_confirm(current_setting('test.walkin')::uuid,current_setting('test.new_token')::uuid,true);raise exception 'foreign confirm allowed';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
do $$ declare r jsonb;begin
 r:=public.walkin_confirm(current_setting('test.walkin')::uuid,current_setting('test.new_token')::uuid,true);
 if (r->>'reward')::numeric<>200 then raise exception 'cash gift missing %',r;end if;
 if public.walkin_confirm(current_setting('test.walkin')::uuid,current_setting('test.new_token')::uuid,true)->>'already_done'<>'true' then raise exception 'repeat failed';end if;
end $$;
reset role;
do $$begin
 if (select count(*) from private.reward_credits where source_appointment_id=current_setting('test.walkin')::uuid)<>1 then raise exception 'duplicate gift';end if;
 if not exists(select 1 from private.checkout_receipts where appointment_id=current_setting('test.walkin')::uuid and completed_by='8bd10000-0000-4000-8000-000000000003' and paid=1000 and qualifies) then raise exception 'receipt attribution failed';end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
select public.reward_save_v2('8bd30000-0000-4000-8000-000000000001','TRY',true,'service',0,1,30,800,'8bd50000-0000-4000-8000-000000000009');
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
select set_config('test.walkin2',public.walkin_create('8bd30000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000001','8bd50000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003')::text,true);
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
do $$ declare q jsonb; id uuid:=current_setting('test.walkin2')::uuid;begin
 q:=public.checkout_quote_v2(id,array[]::uuid[],false);
 if (q->>'due')::numeric<>800 then raise exception 'previous gift not applied';end if;
 perform public.checkout_complete_v2(id,array[]::uuid[],false,800,200,(q->>'gift_id')::uuid,200);
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
do $$ declare t uuid; r jsonb;begin
 select (x->>'token')::uuid into t from jsonb_array_elements(public.walkin_list()) x where x->>'id'=current_setting('test.walkin2');
 r:=public.walkin_confirm(current_setting('test.walkin2')::uuid,t,true);
 if r->>'reward_kind'<>'service' or r->>'reward_service'<>'Massage' then raise exception 'service gift missing %',r;end if;
end $$;
reset role;
select 'PASS QR scope, identity, overlap/active booking, barber stage, no premature award, decline, replay protection, other customer blocked, cash and service gifts and receipt attribution' result;
