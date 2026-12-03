-- =============================================================================
-- Migración 12: Actualizar trg_profiles_purge_user_data para incluir
--               debt_payments, debts y budgets en la purga segura de usuarios
-- =============================================================================

GRANT UPDATE ON TABLE public.debts TO app_user_purger;
GRANT EXECUTE ON FUNCTION public.trg_debt_payments_sync_status() TO app_user_purger;
GRANT EXECUTE ON FUNCTION public.set_updated_at() TO app_user_purger;

GRANT CREATE ON SCHEMA public TO app_user_purger;

CREATE OR REPLACE FUNCTION public.trg_profiles_purge_user_data()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
  -- 1. Pagos de deudas y deudas
  DELETE FROM public.debt_payments
   WHERE user_id = OLD.id;

  DELETE FROM public.debts
   WHERE user_id = OLD.id;

  -- 2. Presupuestos
  DELETE FROM public.budgets
   WHERE user_id = OLD.id;

  -- 3. Movimientos de cuenta
  DELETE FROM public.account_movements
   WHERE user_id = OLD.id;

  -- 4. Transacciones
  DELETE FROM public.transactions
   WHERE user_id = OLD.id;

  -- 5. Cuentas
  DELETE FROM public.accounts
   WHERE user_id = OLD.id;

  -- 6. Categorías
  DELETE FROM public.categories
   WHERE user_id = OLD.id;

  RETURN OLD;
END;
$$;

ALTER FUNCTION public.trg_profiles_purge_user_data() OWNER TO app_user_purger;
REVOKE ALL ON FUNCTION public.trg_profiles_purge_user_data() FROM PUBLIC, anon, authenticated;
REVOKE CREATE ON SCHEMA public FROM app_user_purger;
