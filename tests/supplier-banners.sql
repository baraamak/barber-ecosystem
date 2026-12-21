-- Run fixture in a transaction; roll back after all assertions.
insert into auth.users(id,email) values
('8be10000-0000-4000-8000-000000000001','platform-test@example.invalid'),
('8be10000-0000-4000-8000-000000000002','supplier-test@example.invalid'),
('8be10000-0000-4000-8000-000000000003','customer-test@example.invalid'),
('8be10000-0000-4000-8000-000000000004','other-supplier@example.invalid');
insert into public.profiles(id,display_name,account_type) values
('8be10000-0000-4000-8000-000000000001','Admin','customer'),
('8be10000-0000-4000-8000-000000000002','Supplier','supplier'),
('8be10000-0000-4000-8000-000000000003','Customer','customer'),
('8be10000-0000-4000-8000-000000000004','Other supplier','supplier');
insert into private.platform_ad_admins(user_id) values('8be10000-0000-4000-8000-000000000001');
update auth.users set email_confirmed_at=now() where id='8be10000-0000-4000-8000-000000000001';
insert into auth.mfa_factors(id,user_id,factor_type,status,created_at,updated_at) values('8be90000-0000-4000-8000-00000000aa01','8be10000-0000-4000-8000-000000000001','totp','verified',now(),now());
insert into auth.sessions(id,user_id,aal,factor_id,created_at,updated_at) values('8be90000-0000-4000-8000-00000000aa02','8be10000-0000-4000-8000-000000000001','aal2','8be90000-0000-4000-8000-00000000aa01',now(),now());
select set_config('request.jwt.claims','{"aal":"aal2","session_id":"8be90000-0000-4000-8000-00000000aa02"}',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','8be10000-0000-4000-8000-000000000001',true);
do $$ begin
 if not public.is_platform_ad_admin() then raise exception 'admin not allowed';end if;
 perform public.banner_policy_save('customer','google_fallback',100,'TRY');
 perform public.banner_policy_save('barber','google_only',200,'TRY');
end $$;
select set_config('request.jwt.claim.sub','8be10000-0000-4000-8000-000000000002',true);
do $$ declare item uuid; c uuid;begin
 if public.is_platform_ad_admin() then raise exception 'supplier admin';end if;
 perform public.supplier_save('Test supplier','Istanbul','Test products','https://example.invalid',true);
 item:=public.supplier_product_save(null,'Test clipper','tools','Model',1200,'TRY',null,true);
 perform public.supplier_product_save(item,'Test clipper','tools','Updated model',1250,'TRY',null,true);
 if (public.supplier_settings()->'products'->0) is null then raise exception 'missing update';end if;
 perform public.supplier_product_save(null,'Hidden mask','care','Draft',200,'TRY',null,false);
 if jsonb_array_length(public.supplier_settings()->'products')<>2 then raise exception 'supplier own catalog';end if;
 begin perform public.banner_policy_save('customer','direct',1,'TRY');raise exception 'supplier edits rate';
 exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
 begin perform public.banner_request('Test supplier','Ad test','New tools','https://example.invalid',null,'customer',7,1,'TRY');raise exception 'forged price';
 exception when others then if sqlerrm<>'price_changed' then raise;end if;end;
 c:=public.banner_request('Test supplier','Ad test','New tools','https://example.invalid',null,'customer',7,700,'TRY');
 if not exists(select 1 from jsonb_array_elements(public.banner_settings()->'campaigns') j where j->>'status'='awaiting_payment' and (j->>'quoted_total')::numeric=700) then raise exception 'unlocked quote';end if;
 begin perform public.banner_activate_trial(c);raise exception 'self activation';
 exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
 begin perform public.banner_request('Test supplier','Ad test','New tools','javascript:alert(1)',null,'customer',1,100,'TRY');raise exception 'unsafe URL';exception when check_violation then null;end;
 begin perform public.supplier_product_save(null,'Invalid image','tools','',100,'TRY','data:image/svg+xml;base64,AAAA',true);raise exception 'unsafe image';exception when check_violation then null;end;
end $$;
select set_config('request.jwt.claim.sub','8be10000-0000-4000-8000-000000000004',true);
do $$ begin
 if public.supplier_settings() is not null or jsonb_array_length(public.banner_settings()->'campaigns')<>0 then raise exception 'tenant leak';end if;
 perform public.supplier_save('Other supplier','Istanbul','','https://example.invalid',false);
 begin perform public.supplier_product_save((public.supplier_market()->'products'->0->>'id')::uuid,'Hijack','tools','',100,'TRY',null,true);raise exception 'cross-tenant edit';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8be10000-0000-4000-8000-000000000003',true);
do $$ begin
 if public.banner_settings() is not null or public.banner_pick('8be20000-0000-4000-8000-000000000001')->>'source'<>'google_pending' then raise exception 'unpaid shown';end if;
 if jsonb_array_length(public.supplier_market()->'products')<>1 then raise exception 'draft leak';end if;
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','8be10000-0000-4000-8000-000000000001',true);
do $$ declare c uuid;begin
 c:=(public.banner_settings()->'campaigns'->0->>'id')::uuid;
 perform public.banner_activate_trial(c);
end $$;
select set_config('request.jwt.claim.sub','8be10000-0000-4000-8000-000000000003',true);
do $$ declare x jsonb; c uuid; v uuid:='8be20000-0000-4000-8000-000000000001'; begin
 x:=public.banner_pick(v);
 if x->>'source'<>'direct_trial' or x->'creative'->>'title'<>'Ad test' then raise exception 'direct priority %',x;end if;
 c:=(x->'creative'->>'id')::uuid;
 perform public.banner_event(c,v,false);perform public.banner_event(c,v,false);perform public.banner_event(c,v,true);perform public.banner_event(c,v,true);
end $$;
reset role;
set local role anon;
select set_config('request.jwt.claim.sub','',true);
do $$ begin
 if public.banner_pick('8be20000-0000-4000-8000-000000000001')->>'source'<>'empty' then raise exception 'wrong audience';end if;
 if jsonb_array_length(public.supplier_market()->'products')<>1 then raise exception 'public catalog unavailable';end if;
 if has_function_privilege('anon','public.banner_activate_trial(uuid)','execute') or has_table_privilege('authenticated','private.platform_ad_admins','insert') then raise exception 'admin privilege leaked';end if;
end $$;
reset role;
do $$ begin
 if (select count(*) from private.banner_events)<>1 or (select count(*) from private.banner_events where clicked)<>1 then raise exception 'metrics dedup';end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','8be10000-0000-4000-8000-000000000001',true);
select public.banner_policy_save('customer','google_only',100,'TRY');
select set_config('request.jwt.claim.sub','8be10000-0000-4000-8000-000000000003',true);
do $$ begin if public.banner_pick('8be20000-0000-4000-8000-000000000001')->>'source'<>'google_pending' then raise exception 'google-only not respected';end if;end $$;
reset role;
select 'PASS: catalog privacy, role targeting, admin isolation, quote lock, unpaid campaign, direct priority, Google placeholder and metric deduplication' result;
