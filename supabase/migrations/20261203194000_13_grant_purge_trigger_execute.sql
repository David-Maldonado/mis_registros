-- =============================================================================
-- Migración 13: Conceder EXECUTE en trg_profiles_purge_user_data() a postgres
--               y supabase_auth_admin para que DELETE FROM auth.users / Dashboard
--               pueda ejecutar el trigger BEFORE DELETE ON public.profiles
-- =============================================================================

GRANT EXECUTE ON FUNCTION public.trg_profiles_purge_user_data() TO postgres;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_auth_admin') THEN
    EXECUTE 'GRANT EXECUTE ON FUNCTION public.trg_profiles_purge_user_data() TO supabase_auth_admin';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
    EXECUTE 'GRANT EXECUTE ON FUNCTION public.trg_profiles_purge_user_data() TO service_role';
  END IF;
END;
$$;
