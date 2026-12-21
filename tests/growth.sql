-- Requires platform-admin.sql fixtures; always roll back.
update auth.users set email_confirmed_at=now() where id='8bd10000-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ declare d jsonb;begin
 d:=public.growth_my('generate');if d->>'code' is null then raise exception 'code missing';end if;
 perform set_config('test.referral_code',d->>'code',true);
 if public.growth_my('generate')->>'code'<>d->>'code' then raise exception 'code changed';end if;
 perform public.growth_my('location','{"country":"Türkiye","city":"Istanbul"}');
 begin perform public.growth_admin();raise exception 'nonadmin';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
 if has_table_privilege('authenticated','private.growth_referrals','insert') then raise exception 'direct inserts';end if;
end $$;
reset role;
insert into auth.users(id,email,created_at,raw_user_meta_data) values
 ('8bc10000-0000-4000-8000-000000000001','referral-shop@example.invalid',now(),jsonb_build_object('referral_code',current_setting('test.referral_code'))),
 ('8bc10000-0000-4000-8000-000000000002','invalid-ref@example.invalid',now(),'{"referral_code":"invalid"}');
-- Editing signup metadata of an existing account cannot create a referral.
update auth.users set raw_user_meta_data=jsonb_build_object('referral_code',current_setting('test.referral_code')) where id='8bd10000-0000-4000-8000-000000000002';
do $$begin
 if (select count(*) from private.growth_referrals)<>1 then raise exception 'attribution not restricted to signup';end if;
end $$;
insert into public.profiles(id,display_name,account_type) values('8bc10000-0000-4000-8000-000000000001','Supplier Invitee','supplier');
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$begin
 if public.growth_my()->>'joined'<>'1' or public.growth_my()->>'confirmed'<>'0' or public.growth_my()->>'approved'<>'0' then raise exception 'unverified credit';end if;
end $$;
select set_config('request.jwt.claim.sub','8bc10000-0000-4000-8000-000000000001',true);
do $$begin if public.growth_my()->>'eligible'<>'false' then raise exception 'unconfirmed access';end if;end $$;
reset role;
update auth.users set email_confirmed_at=now() where id='8bc10000-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('request.jwt.claim.sub','8bc10000-0000-4000-8000-000000000001',true);
select public.growth_my('location','{"country":"Türkiye","city":"Istanbul"}');
select set_config('request.jwt.claim.sub','8be90000-0000-4000-8000-000000000001',true);
do $$begin
 if public.growth_admin()->>'confirmed'<>'1' then raise exception 'verified not counted';end if;
 begin perform public.growth_admin('review','{"invited_id":"8bc10000-0000-4000-8000-000000000001","state":"approved"}');raise exception 'bad approval';exception when others then if sqlerrm<>'activity_required' then raise;end if;end;
 if not exists(select from jsonb_array_elements(public.growth_admin('cities','{"search":"Istanbul"}')) c where c->>'accounts'='2' and c->>'referred'='1' and c->>'suppliers'='1') then raise exception 'city aggregation';end if;
end $$;
reset role;
insert into private.supplier_stores(id,owner_id,name,city,published) values('8bc20000-0000-4000-8000-000000000001','8bc10000-0000-4000-8000-000000000001','Growth Test Store','Istanbul',true);
insert into private.supplier_products(store_id,name,category,price,currency,published) values('8bc20000-0000-4000-8000-000000000001','Test Scissors','tools',10,'TRY',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','8be90000-0000-4000-8000-000000000001',true);
select public.growth_admin('review','{"invited_id":"8bc10000-0000-4000-8000-000000000001","state":"approved"}');
select public.growth_admin('review','{"invited_id":"8bc10000-0000-4000-8000-000000000001","state":"approved"}');
do $$begin
 if public.growth_admin()->>'approved'<>'1' then raise exception 'repeated credit';end if;
 begin perform public.growth_admin('recognition','{"user_id":"8bc10000-0000-4000-8000-000000000001","grant":true}');raise exception 'early not enabled';exception when others then if sqlerrm<>'activity_required' then raise;end if;end;
 if not exists(select from jsonb_array_elements(public.growth_admin('referrals')) r where r->>'activity'='true') then raise exception 'activity missing';end if;
end $$;
select public.growth_admin('configure','{"accepting":false,"early_enabled":true}');
select public.growth_admin('recognition','{"user_id":"8bc10000-0000-4000-8000-000000000001","grant":true}');
select set_config('request.jwt.claim.sub','8bc10000-0000-4000-8000-000000000001',true);
do $$begin
 if public.growth_my()->>'early'<>'true' or public.growth_my()->>'invited_state'<>'approved' or public.growth_my()->>'approved'<>'0' then raise exception 'badge/privacy';end if;
end $$;
select public.growth_my('location','{"country":"","city":""}');
reset role;
insert into auth.users(id,email,created_at,raw_user_meta_data) values('8bc10000-0000-4000-8000-000000000003','paused-ref@example.invalid',now(),jsonb_build_object('referral_code',current_setting('test.referral_code')));
do $$begin
 if (select count(*) from private.growth_referrals)<>1 then raise exception 'paused attribution';end if;
 if exists(select from private.growth_locations where user_id='8bc10000-0000-4000-8000-000000000001') then raise exception 'location not removed';end if;
 if has_function_privilege('anon','public.growth_my(text,jsonb)','execute') then raise exception 'anon';end if;
 if (select enabled from private.payment_configuration where singleton) then raise exception 'gateway enabled';end if;
end $$;
select 'PASS immutable signup referrals, verification, activity, review, idempotency, optional city, recognition, paused intake and no financial effects' result;
