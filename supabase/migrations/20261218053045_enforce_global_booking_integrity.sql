-- Enforce booking integrity for both the mobile RPC and direct manager writes.
-- The linked account is derived from the customer row and never trusted from the client.
ALTER TABLE public.appointments ADD COLUMN booked_user_id uuid;

UPDATE public.appointments a
SET booked_user_id=c.user_id
FROM public.customers c
WHERE c.id=a.customer_id AND a.booked_user_id IS DISTINCT FROM c.user_id;

CREATE UNIQUE INDEX appointments_one_active_per_linked_user
ON public.appointments(booked_user_id)
WHERE booked_user_id IS NOT NULL AND status IN ('pending','confirmed');

CREATE FUNCTION private.guard_appointment_integrity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=''
AS $guard$
DECLARE linked_user uuid; actual_branch uuid;
BEGIN
  -- A trigger-only internal function; RLS on the outer statement still decides access.
  SELECT c.user_id,c.branch_id INTO linked_user,actual_branch
    FROM public.customers c WHERE c.id=NEW.customer_id FOR SHARE;
  IF NOT FOUND OR actual_branch IS DISTINCT FROM NEW.branch_id THEN
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='appointment_customer_branch_mismatch';
  END IF;
  NEW.booked_user_id:=linked_user;

  IF NEW.service_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.services s WHERE s.id=NEW.service_id AND s.branch_id=NEW.branch_id
  ) THEN
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='appointment_service_branch_mismatch';
  END IF;

  IF NEW.status IN ('pending','confirmed') AND NEW.barber_user_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.branch_barbers bb
    WHERE bb.branch_id=NEW.branch_id AND bb.barber_user_id=NEW.barber_user_id AND bb.is_active
  ) THEN
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='appointment_barber_not_assigned';
  END IF;
  RETURN NEW;
END $guard$;

REVOKE ALL ON FUNCTION private.guard_appointment_integrity() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER guard_appointment_integrity
BEFORE INSERT OR UPDATE OF branch_id,customer_id,service_id,barber_user_id,status,booked_user_id
ON public.appointments FOR EACH ROW EXECUTE FUNCTION private.guard_appointment_integrity();

-- Protect against changing a linked account or branch behind an existing booking.
-- The auth-user deletion cascade may clear the link after the referenced user no longer exists.
CREATE FUNCTION private.guard_customer_booking_identity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=''
AS $guard$
BEGIN
  IF NEW.branch_id IS DISTINCT FROM OLD.branch_id AND EXISTS (
    SELECT 1 FROM public.appointments a WHERE a.customer_id=OLD.id
  ) THEN
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='customer_with_bookings_cannot_move_branch';
  END IF;
  IF OLD.user_id IS NOT NULL AND NEW.user_id IS DISTINCT FROM OLD.user_id AND EXISTS (
    SELECT 1 FROM public.appointments a WHERE a.customer_id=OLD.id
  ) AND NOT (NEW.user_id IS NULL AND NOT EXISTS (SELECT 1 FROM auth.users u WHERE u.id=OLD.user_id))
  THEN
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='customer_with_bookings_cannot_change_link';
  END IF;
  RETURN NEW;
END $guard$;

REVOKE ALL ON FUNCTION private.guard_customer_booking_identity() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER guard_customer_booking_identity
BEFORE UPDATE OF branch_id,user_id ON public.customers
FOR EACH ROW EXECUTE FUNCTION private.guard_customer_booking_identity();

-- When a previously unlinked customer is linked, or an auth user is deleted, synchronize
-- the derived account on their appointments using the same unique index and guard.
CREATE FUNCTION private.sync_customer_booking_identity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=''
AS $sync$
BEGIN
  IF NEW.user_id IS DISTINCT FROM OLD.user_id THEN
    UPDATE public.appointments SET booked_user_id=NEW.user_id WHERE customer_id=NEW.id;
  END IF;
  RETURN NEW;
END $sync$;
REVOKE ALL ON FUNCTION private.sync_customer_booking_identity() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER sync_customer_booking_identity
AFTER UPDATE OF user_id ON public.customers
FOR EACH ROW EXECUTE FUNCTION private.sync_customer_booking_identity();
NOTIFY pgrst,'reload schema';