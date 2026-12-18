-- Keep elevated mobile implementations out of the exposed API schema. The public
-- RPC signatures remain unchanged and run as the caller, not as postgres.

ALTER FUNCTION public.mobile_agenda() SET SCHEMA private;
REVOKE ALL ON FUNCTION private.mobile_agenda() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.mobile_agenda() TO authenticated;
CREATE FUNCTION public.mobile_agenda() RETURNS TABLE(id uuid, starts_at timestamp with time zone, service text, counterpart text, branch text, status text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=''
AS $wrapper$ SELECT * FROM private.mobile_agenda(); $wrapper$;
REVOKE ALL ON FUNCTION public.mobile_agenda() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mobile_agenda() TO authenticated;

ALTER FUNCTION public.mobile_barber_services() SET SCHEMA private;
REVOKE ALL ON FUNCTION private.mobile_barber_services() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.mobile_barber_services() TO authenticated;
CREATE FUNCTION public.mobile_barber_services() RETURNS TABLE(id uuid, label text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=''
AS $wrapper$ SELECT * FROM private.mobile_barber_services(); $wrapper$;
REVOKE ALL ON FUNCTION public.mobile_barber_services() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mobile_barber_services() TO authenticated;

ALTER FUNCTION public.mobile_book(uuid) SET SCHEMA private;
REVOKE ALL ON FUNCTION private.mobile_book(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.mobile_book(uuid) TO authenticated;
CREATE FUNCTION public.mobile_book(slot uuid) RETURNS void
LANGUAGE sql SECURITY INVOKER SET search_path=''
AS $wrapper$ SELECT private.mobile_book(slot); $wrapper$;
REVOKE ALL ON FUNCTION public.mobile_book(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mobile_book(uuid) TO authenticated;

ALTER FUNCTION public.mobile_cancel(uuid,boolean) SET SCHEMA private;
REVOKE ALL ON FUNCTION private.mobile_cancel(uuid,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.mobile_cancel(uuid,boolean) TO authenticated;
CREATE FUNCTION public.mobile_cancel(booking uuid, acknowledge_late boolean) RETURNS void
LANGUAGE sql SECURITY INVOKER SET search_path=''
AS $wrapper$ SELECT private.mobile_cancel(booking,acknowledge_late); $wrapper$;
REVOKE ALL ON FUNCTION public.mobile_cancel(uuid,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mobile_cancel(uuid,boolean) TO authenticated;

ALTER FUNCTION public.mobile_invite(uuid) SET SCHEMA private;
REVOKE ALL ON FUNCTION private.mobile_invite(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.mobile_invite(uuid) TO authenticated;
CREATE FUNCTION public.mobile_invite(branch uuid) RETURNS uuid
LANGUAGE sql SECURITY INVOKER SET search_path=''
AS $wrapper$ SELECT private.mobile_invite(branch); $wrapper$;
REVOKE ALL ON FUNCTION public.mobile_invite(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mobile_invite(uuid) TO authenticated;

ALTER FUNCTION public.mobile_join(uuid) SET SCHEMA private;
REVOKE ALL ON FUNCTION private.mobile_join(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.mobile_join(uuid) TO authenticated;
CREATE FUNCTION public.mobile_join(code uuid) RETURNS void
LANGUAGE sql SECURITY INVOKER SET search_path=''
AS $wrapper$ SELECT private.mobile_join(code); $wrapper$;
REVOKE ALL ON FUNCTION public.mobile_join(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mobile_join(uuid) TO authenticated;

ALTER FUNCTION public.mobile_offer(uuid,timestamp with time zone) SET SCHEMA private;
REVOKE ALL ON FUNCTION private.mobile_offer(uuid,timestamp with time zone) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.mobile_offer(uuid,timestamp with time zone) TO authenticated;
CREATE FUNCTION public.mobile_offer(service uuid, at_time timestamp with time zone) RETURNS void
LANGUAGE sql SECURITY INVOKER SET search_path=''
AS $wrapper$ SELECT private.mobile_offer(service,at_time); $wrapper$;
REVOKE ALL ON FUNCTION public.mobile_offer(uuid,timestamp with time zone) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mobile_offer(uuid,timestamp with time zone) TO authenticated;

ALTER FUNCTION public.mobile_open_times() SET SCHEMA private;
REVOKE ALL ON FUNCTION private.mobile_open_times() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.mobile_open_times() TO authenticated;
CREATE FUNCTION public.mobile_open_times() RETURNS TABLE(id uuid, starts_at timestamp with time zone, shop text, branch text, city text, service text, barber text, price numeric, currency text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=''
AS $wrapper$ SELECT * FROM private.mobile_open_times(); $wrapper$;
REVOKE ALL ON FUNCTION public.mobile_open_times() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mobile_open_times() TO authenticated;

ALTER FUNCTION public.mobile_staff() SET SCHEMA private;
REVOKE ALL ON FUNCTION private.mobile_staff() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.mobile_staff() TO authenticated;
CREATE FUNCTION public.mobile_staff() RETURNS TABLE(branch_id uuid, barber_id uuid, name text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=''
AS $wrapper$ SELECT * FROM private.mobile_staff(); $wrapper$;
REVOKE ALL ON FUNCTION public.mobile_staff() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.mobile_staff() TO authenticated;

CREATE OR REPLACE FUNCTION private.mobile_open_times()
 RETURNS TABLE(id uuid, starts_at timestamp with time zone, shop text, branch text, city text, service text, barber text, price numeric, currency text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select t.id,t.starts_at,sh.name,b.name,b.city,s.name,p.display_name,s.price,s.currency::text
 from public.offered_times t join public.services s on s.id=t.service_id join public.branches b on b.id=s.branch_id
 join public.shops sh on sh.id=b.shop_id join public.profiles p on p.id=t.barber_id
 join public.branch_barbers bb on bb.branch_id=b.id and bb.barber_user_id=t.barber_id
 where auth.uid() is not null and bb.is_active and b.is_active and sh.public_listing and s.is_active and t.starts_at between now() and now()+interval '72 hours'
 and not exists(select 1 from public.appointments a where a.barber_user_id=t.barber_id and a.status in ('pending','confirmed')
 and tstzrange(a.starts_at,a.ends_at,'[)') && tstzrange(t.starts_at,t.starts_at+make_interval(mins=>s.duration_minutes),'[)'))
 order by t.starts_at,t.id
$function$
;
NOTIFY pgrst,'reload schema';