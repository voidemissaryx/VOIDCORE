CREATE OR REPLACE FUNCTION public.voidcore_record_usage(p_user_id uuid, p_delta_bytes bigint)
RETURNS public.user_entitlements
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  e public.user_entitlements;
  iran_today date := (now() at time zone 'Asia/Tehran')::date;
  caller_role text := current_setting('request.jwt.claim.role', true);
BEGIN
  IF caller_role IS DISTINCT FROM 'service_role' AND auth.uid() IS DISTINCT FROM p_user_id THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  IF p_delta_bytes < 0 OR p_delta_bytes > 1073741824 THEN
    RAISE EXCEPTION 'invalid usage delta';
  END IF;

  SELECT * INTO e FROM public.voidcore_get_entitlement(p_user_id);

  -- Once the daily Free quota is exhausted, ignore further usage until Tehran midnight.
  IF e.plan_name = 'Free' AND e.free_quota_blocked THEN
    RETURN e;
  END IF;

  UPDATE public.user_entitlements
    SET used_bytes = LEAST(volume_bytes, used_bytes + p_delta_bytes),
        last_usage_sync_at = now(),
        updated_at = now()
    WHERE user_id = p_user_id
    RETURNING * INTO e;

  IF e.volume_bytes > 0 AND e.used_bytes >= e.volume_bytes THEN
    IF e.plan_name <> 'Free' THEN
      -- Paid plans that expire or run out return to a blocked Free state until tomorrow.
      UPDATE public.user_entitlements
        SET plan_name = 'Free',
            volume_bytes = 524288000,
            used_bytes = 0,
            starts_at = NULL,
            expires_at = NULL,
            quota_day = iran_today,
            free_quota_blocked = true,
            updated_at = now()
        WHERE user_id = p_user_id
        RETURNING * INTO e;
    ELSE
      -- Free users are also blocked as soon as their daily allowance is consumed.
      UPDATE public.user_entitlements
        SET free_quota_blocked = true,
            updated_at = now()
        WHERE user_id = p_user_id
        RETURNING * INTO e;
    END IF;
  END IF;

  RETURN e;
END;
$function$;
