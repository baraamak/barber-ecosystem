-- Monetization setup is separate from salon organizations, appointments and loyalty.
-- No provider is enabled by this migration. Draft setup cannot activate billing.
create table private.revenue_entities(
 id uuid primary key default gen_random_uuid(),
 kind text not null check(kind in ('individual','company')),
 legal_name text check(legal_name is null or length(btrim(legal_name)) between 2 and 180),
 country text not null check(country~'^[A-Z]{2}$'),
 reporting_currency text not null check(reporting_currency~'^[A-Z]{3}$'),
 created_at timestamptz not null default now()
);
create table private.revenue_preferences(singleton boolean primary key default true check(singleton),planned_entity uuid not null references private.revenue_entities(id));
with e as (insert into private.revenue_entities(kind,country,reporting_currency) values('individual','TR','TRY') returning id)
insert into private.revenue_preferences(singleton,planned_entity) select true,id from e;
create table private.revenue_accounts(
 id uuid primary key default gen_random_uuid(),
 entity_id uuid not null references private.revenue_entities(id),
 channel text not null check(channel in ('google_play','apple_store','galaxy_store','admob','adsense','web_gateway')),
 setup_state text not null default 'not_started' check(setup_state in ('not_started','in_progress','ready_for_review')),
 provider text check(provider is null or provider~'^[a-z0-9_-]{2,40}$'),
 account_reference text check(account_reference is null or length(account_reference) between 1 and 180),
 connected_at timestamptz,retired_at timestamptz,
 created_at timestamptz not null default now(),
 unique(entity_id,channel),
 check((connected_at is null and provider is null and account_reference is null and retired_at is null) or (connected_at is not null and provider is not null and account_reference is not null and setup_state='ready_for_review' and (retired_at is null or retired_at>=connected_at)))
);
create unique index revenue_one_connected_channel on private.revenue_accounts(channel) where connected_at is not null and retired_at is null;
create unique index revenue_unique_provider_account on private.revenue_accounts(channel,provider,account_reference) where connected_at is not null;
insert into private.revenue_accounts(entity_id,channel) select e.id,c.channel from private.revenue_entities e cross join unnest(array['google_play','apple_store','galaxy_store','admob','adsense','web_gateway']) c(channel);
-- Provider-confirmed reporting; statement references are unique within the verified account.
-- Values are in major currency units, including currencies using 0 or 3 decimal places.
-- This ledger is not a bank balance, tax return or an entitlement/payment authorization.
create table private.revenue_statement_lines(
 id uuid primary key default gen_random_uuid(),
 account_id uuid not null references private.revenue_accounts(id),
 external_ref text not null check(length(external_ref) between 1 and 200),
 category text not null check(category in ('subscription','salon_ad','barber_ad','supplier_ad','ad_network','other')),
 currency text not null check(currency~'^[A-Z]{3}$'),
 period_start date not null,period_end date not null check(period_end>=period_start),
 gross numeric(18,4) not null check(gross between 0 and 1000000000000),
 fees numeric(18,4) not null check(fees between 0 and 1000000000000),
 taxes numeric(18,4) not null check(taxes between 0 and 1000000000000),
 refunds numeric(18,4) not null check(refunds between 0 and 1000000000000),
 net numeric(19,4) generated always as (gross-fees-taxes-refunds) stored,
 imported_at timestamptz not null default now(),
 unique(account_id,external_ref)
);
create index revenue_statement_entity_idx on private.revenue_statement_lines(account_id,period_end desc);
alter table private.revenue_entities enable row level security;
alter table private.revenue_preferences enable row level security;
alter table private.revenue_accounts enable row level security;
alter table private.revenue_statement_lines enable row level security;
revoke all on private.revenue_entities,private.revenue_preferences,private.revenue_accounts,private.revenue_statement_lines from public,anon,authenticated;
-- Preserve the receiving account of each direct checkout, independently of future planning.
alter table private.payment_orders add column revenue_account_id uuid references private.revenue_accounts(id);
create function private.bind_revenue_order() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='UPDATE' then
  if new.revenue_account_id is distinct from old.revenue_account_id then raise exception 'revenue_account_locked';end if;return new;
 end if;
 perform 1 from private.payment_configuration c where c.singleton and c.enabled and c.provider=new.provider for share;
 if not found then raise exception 'gateway_not_configured';end if;
 select a.id into new.revenue_account_id from private.revenue_accounts a where a.channel='web_gateway' and a.connected_at is not null and a.retired_at is null and a.provider=new.provider for share;
 if not found then raise exception 'revenue_channel_not_connected';end if;
 return new;
end $$;
revoke all on function private.bind_revenue_order() from public,anon,authenticated;
create trigger revenue_order_binding before insert or update of revenue_account_id on private.payment_orders for each row execute function private.bind_revenue_order();

-- MFA-protected admin can only edit drafts and the *planned* entity, not connect providers.
create function private.revenue_manage(action text,payload jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare e private.revenue_entities%rowtype; a private.revenue_accounts%rowtype; target uuid; nm text; c text; cur text; k text;
begin
 perform private.platform_require_admin();
 if action='settings' then
  return jsonb_build_object('planned_entity',(select planned_entity from private.revenue_preferences where singleton),
   'entities',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at,z.id) from (select e0.*,exists(select 1 from private.revenue_accounts ac where ac.entity_id=e0.id and ac.connected_at is not null) locked from private.revenue_entities e0) z),'[]'::jsonb),
   'accounts',coalesce((select jsonb_agg(to_jsonb(z) order by z.channel,z.created_at) from (select id,entity_id,channel,setup_state,provider,connected_at,retired_at,created_at from private.revenue_accounts) z),'[]'::jsonb),
   'totals',coalesce((select jsonb_agg(to_jsonb(z) order by z.entity_id,z.currency,z.category,z.channel) from (
     select ac.entity_id,ac.channel,l.currency,l.category,sum(l.gross) gross,sum(l.fees) fees,sum(l.taxes) taxes,sum(l.refunds) refunds,sum(l.net) net,count(*) lines from private.revenue_statement_lines l join private.revenue_accounts ac on ac.id=l.account_id group by ac.entity_id,ac.channel,l.currency,l.category) z),'[]'::jsonb),
   'recent',coalesce((select jsonb_agg(to_jsonb(z) order by z.imported_at desc) from (select l.id,ac.entity_id,ac.channel,l.category,l.currency,l.period_start,l.period_end,l.gross,l.fees,l.taxes,l.refunds,l.net,l.imported_at from private.revenue_statement_lines l join private.revenue_accounts ac on ac.id=l.account_id order by l.imported_at desc,l.id limit 100) z),'[]'::jsonb),
   'orders',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select o.id,ac.entity_id,o.amount_minor,o.currency,o.status,o.kind,o.created_at from private.payment_orders o left join private.revenue_accounts ac on ac.id=o.revenue_account_id order by o.created_at desc,o.id limit 100) z),'[]'::jsonb),
   'gateway_enabled',(select enabled from private.payment_configuration where singleton));
 elsif action='save_entity' then
  target:=nullif(payload->>'id','')::uuid;nm:=nullif(btrim(payload->>'legal_name'),'');c:=upper(btrim(payload->>'country'));cur:=upper(btrim(payload->>'reporting_currency'));k:=payload->>'kind';
  if nm is not null and length(nm) not between 2 and 180 or c is null or c!~'^[A-Z]{2}$' or cur is null or cur!~'^[A-Z]{3}$' or k is null or k not in ('individual','company') then raise exception 'invalid_profile';end if;
  if target is null then
   insert into private.revenue_entities(kind,legal_name,country,reporting_currency) values(k,nm,c,cur) returning id into target;
   insert into private.revenue_accounts(entity_id,channel) select target,x from unnest(array['google_play','apple_store','galaxy_store','admob','adsense','web_gateway']) x;
  else
   select * into e from private.revenue_entities x where x.id=target for update;
   if not found or e.kind<>k then raise exception 'invalid_profile';end if;
   if exists(select 1 from private.revenue_accounts ac where ac.entity_id=target and ac.connected_at is not null) then raise exception 'profile_locked';end if;
   update private.revenue_entities x set legal_name=nm,country=c,reporting_currency=cur where x.id=target;
  end if;
  perform private.platform_log('revenue_profile_saved',target::text);return jsonb_build_object('id',target);
 elsif action='select_entity' then
  target:=(payload->>'id')::uuid;
  if not exists(select 1 from private.revenue_entities x where x.id=target) then raise exception 'invalid_profile';end if;
  update private.revenue_preferences set planned_entity=target where singleton;
  perform private.platform_log('revenue_planned_profile',target::text);return '{}'::jsonb;
 elsif action='setup_state' then
  target:=(payload->>'id')::uuid;k:=payload->>'state';
  if k is null or k not in ('not_started','in_progress','ready_for_review') then raise exception 'invalid_setup_state';end if;
  update private.revenue_accounts x set setup_state=k where x.id=target and x.connected_at is null;
  if not found then raise exception 'channel_locked';end if;
  perform private.platform_log('revenue_channel_setup',target::text);return '{}'::jsonb;
 else raise exception 'invalid_action';end if;
end $$;
create function public.revenue_manage(action text,payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select private.revenue_manage(action,payload)$$;
revoke all on function private.revenue_manage(text,jsonb),public.revenue_manage(text,jsonb) from public,anon,authenticated;
grant execute on function private.revenue_manage(text,jsonb),public.revenue_manage(text,jsonb) to authenticated;

-- Trusted server adapter ONLY after external identity, account and compliance verification.
-- Does not enable gateway or implement a store SDK. Historical account attribution is immutable.
create function private.revenue_connect(account uuid,provider_name text,external_account text) returns void language plpgsql security definer set search_path='' as $$
declare a private.revenue_accounts%rowtype; e private.revenue_entities%rowtype;
begin
 perform pg_advisory_xact_lock(hashtext('revenue_connection'));
 select * into a from private.revenue_accounts x where x.id=account;
 if not found then raise exception 'invalid_channel';end if;
 select * into e from private.revenue_entities x where x.id=a.entity_id for update;
 select * into a from private.revenue_accounts x where x.id=account for update;
 if a.connected_at is not null or a.setup_state<>'ready_for_review' or e.legal_name is null or provider_name is null or provider_name!~'^[a-z0-9_-]{2,40}$' or external_account is null or length(btrim(external_account)) not between 1 and 180 then raise exception 'channel_not_ready';end if;
 if (a.channel<>'web_gateway' and a.channel<>provider_name) or (a.channel='web_gateway' and provider_name in ('google_play','apple_store','galaxy_store','admob','adsense')) then raise exception 'wrong_provider';end if;
 if a.channel='web_gateway' then
  perform 1 from private.payment_configuration c where c.singleton for update;
  if (select enabled from private.payment_configuration where singleton) or exists(select 1 from private.payment_orders x where x.status='pending') then raise exception 'pause_gateway_and_reconcile';end if;
 end if;
 update private.revenue_accounts x set retired_at=now() where x.channel=a.channel and x.connected_at is not null and x.retired_at is null;
 update private.revenue_accounts x set provider=provider_name,account_reference=btrim(external_account),connected_at=now() where x.id=account;
end $$;
create function public.revenue_connect(account uuid,provider_name text,external_account text) returns void language sql security invoker set search_path='' as $$select private.revenue_connect(account,provider_name,external_account)$$;
revoke all on function private.revenue_connect(uuid,text,text),public.revenue_connect(uuid,text,text) from public,anon,authenticated;
grant execute on function private.revenue_connect(uuid,text,text),public.revenue_connect(uuid,text,text) to service_role;

-- Adapter imports real external statement lines ONLY, no editable manual revenue.
-- Equal replay is safe; modified replay is rejected. Refunds/adjustments use separate references.
create function private.revenue_report_line(account uuid,reference text,kind text,curr text,starts date,ends date,amount numeric,fee numeric,tax numeric,refund numeric) returns uuid language plpgsql security definer set search_path='' as $$
declare a private.revenue_accounts%rowtype;l private.revenue_statement_lines%rowtype; item uuid;
begin
 select * into a from private.revenue_accounts x where x.id=account and x.connected_at is not null;
 if not found then raise exception 'unverified_revenue_channel';end if;
 if (a.channel in ('admob','adsense') and kind<>'ad_network') or (a.channel not in ('admob','adsense') and kind='ad_network') then raise exception 'wrong_revenue_category';end if;
 if reference is null or length(btrim(reference)) not between 1 and 200 or curr is null or curr!~'^[A-Z]{3}$' or starts is null or ends is null or ends<starts or ends>current_date or amount is null or fee is null or tax is null or refund is null or amount<>round(amount,4) or fee<>round(fee,4) or tax<>round(tax,4) or refund<>round(refund,4) then raise exception 'invalid_report';end if;
 insert into private.revenue_statement_lines(account_id,external_ref,category,currency,period_start,period_end,gross,fees,taxes,refunds)
 values(account,btrim(reference),kind,curr,starts,ends,amount,fee,tax,refund) on conflict(account_id,external_ref) do nothing returning id into item;
 if item is not null then return item;end if;
 select * into l from private.revenue_statement_lines x where x.account_id=account and x.external_ref=btrim(reference);
 if (l.category,l.currency,l.period_start,l.period_end,l.gross,l.fees,l.taxes,l.refunds) is distinct from (kind,curr,starts,ends,amount,fee,tax,refund) then raise exception 'statement_reference_conflict';end if;
 return l.id;
end $$;
create function public.revenue_report_line(account uuid,reference text,kind text,curr text,starts date,ends date,amount numeric,fee numeric,tax numeric,refund numeric) returns uuid language sql security invoker set search_path='' as $$select private.revenue_report_line(account,reference,kind,curr,starts,ends,amount,fee,tax,refund)$$;
revoke all on function private.revenue_report_line(uuid,text,text,text,date,date,numeric,numeric,numeric,numeric),public.revenue_report_line(uuid,text,text,text,date,date,numeric,numeric,numeric,numeric) from public,anon,authenticated;
grant execute on function private.revenue_report_line(uuid,text,text,text,date,date,numeric,numeric,numeric,numeric),public.revenue_report_line(uuid,text,text,text,date,date,numeric,numeric,numeric,numeric) to service_role;
