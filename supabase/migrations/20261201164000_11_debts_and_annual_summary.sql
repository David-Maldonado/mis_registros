-- =============================================================================
-- Migración 11:
--   1. get_annual_monthly_summary: resumen de los 12 meses en 1 sola consulta
--   2. Tablas public.debts y public.debt_payments con RLS estricta y triggers
--   3. get_debts_overview: lectura consolidada de deudas y avance de pagos
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Optimización: resumen anual de 12 meses en una única llamada RPC
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_annual_monthly_summary(
  p_year integer,
  p_currency_code text DEFAULT 'PYG'
)
RETURNS TABLE (
  month integer,
  currency_code text,
  income_total numeric(18,4),
  gross_expense_total numeric(18,4),
  refund_total numeric(18,4),
  net_expense_total numeric(18,4),
  monthly_balance numeric(18,4),
  transfer_total numeric(18,4),
  adjustment_net_total numeric(18,4)
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_user_id uuid;
  v_timezone text;
  v_currency_code text;
  v_start timestamptz;
  v_end timestamptz;
BEGIN
  v_user_id := auth.uid();
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Autenticación requerida.'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_year IS NULL OR p_year < 1970 OR p_year > 2100 THEN
    RAISE EXCEPTION 'Año fuera de rango válido.'
      USING ERRCODE = 'invalid_parameter_value';
  END IF;

  SELECT COALESCE(p.timezone, 'America/Asuncion')
    INTO v_timezone
    FROM public.profiles p
   WHERE p.id = v_user_id;

  IF v_timezone IS NULL THEN
    v_timezone := 'America/Asuncion';
  END IF;

  v_currency_code := COALESCE(NULLIF(btrim(p_currency_code), ''), 'PYG');
  v_start := make_timestamptz(p_year, 1, 1, 0, 0, 0, v_timezone);
  v_end := (make_timestamp(p_year, 1, 1, 0, 0, 0) + interval '1 year') AT TIME ZONE v_timezone;

  RETURN QUERY
  WITH months AS (
    SELECT generate_series(1, 12)::integer AS m
  ),
  tx_agg AS (
    SELECT
      EXTRACT(MONTH FROM (t.occurred_at AT TIME ZONE v_timezone))::integer AS m,
      COALESCE(SUM(CASE WHEN t.type = 'income' THEN t.amount ELSE 0 END), 0)::numeric(18,4) AS inc_total,
      COALESCE(SUM(CASE WHEN t.type = 'expense' THEN t.amount ELSE 0 END), 0)::numeric(18,4) AS gross_exp,
      COALESCE(SUM(CASE WHEN t.type = 'refund' THEN t.amount ELSE 0 END), 0)::numeric(18,4) AS ref_total,
      COALESCE(SUM(CASE WHEN t.type = 'transfer' THEN t.amount ELSE 0 END), 0)::numeric(18,4) AS trf_total,
      COALESCE(SUM(CASE WHEN t.type = 'adjustment' THEN am.signed_amount ELSE 0 END), 0)::numeric(18,4) AS adj_net
    FROM public.transactions t
    JOIN public.currencies cur ON cur.id = t.currency_id
    LEFT JOIN public.account_movements am
      ON am.transaction_id = t.id
     AND t.type = 'adjustment'
    WHERE t.user_id = v_user_id
      AND t.status = 'posted'
      AND cur.code = v_currency_code
      AND t.occurred_at >= v_start
      AND t.occurred_at < v_end
    GROUP BY EXTRACT(MONTH FROM (t.occurred_at AT TIME ZONE v_timezone))::integer
  )
  SELECT
    months.m AS month,
    v_currency_code AS currency_code,
    COALESCE(ta.inc_total, 0)::numeric(18,4) AS income_total,
    COALESCE(ta.gross_exp, 0)::numeric(18,4) AS gross_expense_total,
    COALESCE(ta.ref_total, 0)::numeric(18,4) AS refund_total,
    GREATEST(0, COALESCE(ta.gross_exp, 0) - COALESCE(ta.ref_total, 0))::numeric(18,4) AS net_expense_total,
    (COALESCE(ta.inc_total, 0) - GREATEST(0, COALESCE(ta.gross_exp, 0) - COALESCE(ta.ref_total, 0)))::numeric(18,4) AS monthly_balance,
    COALESCE(ta.trf_total, 0)::numeric(18,4) AS transfer_total,
    COALESCE(ta.adj_net, 0)::numeric(18,4) AS adjustment_net_total
  FROM months
  LEFT JOIN tx_agg ta ON ta.m = months.m
  ORDER BY months.m ASC;
END;
$$;

REVOKE ALL ON FUNCTION public.get_annual_monthly_summary(integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_annual_monthly_summary(integer, text) TO authenticated;

-- -----------------------------------------------------------------------------
-- 2. Tabla de Deudas (public.debts)
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.debts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  currency_id uuid NOT NULL REFERENCES public.currencies(id) ON DELETE RESTRICT,
  name text NOT NULL CHECK (btrim(name) <> ''),
  creditor text,
  total_amount numeric(18,4) NOT NULL CHECK (total_amount > 0),
  installments_count integer CHECK (installments_count IS NULL OR installments_count > 0),
  due_date date,
  notes text,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paid', 'cancelled')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_debts_user_status
  ON public.debts (user_id, status, due_date);

CREATE TRIGGER trg_debts_set_updated_at
  BEFORE UPDATE ON public.debts
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

ALTER TABLE public.debts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.debts FORCE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.debts FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.debts TO authenticated;
GRANT SELECT, DELETE ON TABLE public.debts TO app_user_purger;

CREATE POLICY debts_select_own ON public.debts
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());

CREATE POLICY debts_insert_own ON public.debts
  FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid());

CREATE POLICY debts_update_own ON public.debts
  FOR UPDATE TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE POLICY debts_delete_own ON public.debts
  FOR DELETE TO authenticated
  USING (user_id = auth.uid());

CREATE POLICY debts_postgres_all ON public.debts
  FOR ALL TO postgres
  USING (true)
  WITH CHECK (true);

CREATE POLICY debts_purger_all ON public.debts
  FOR ALL TO app_user_purger
  USING (true)
  WITH CHECK (true);

-- -----------------------------------------------------------------------------
-- 3. Tabla de Pagos de Deudas (public.debt_payments)
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.debt_payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  debt_id uuid NOT NULL REFERENCES public.debts(id) ON DELETE CASCADE,
  transaction_id uuid REFERENCES public.transactions(id) ON DELETE SET NULL,
  amount numeric(18,4) NOT NULL CHECK (amount > 0),
  paid_at timestamptz NOT NULL DEFAULT now(),
  notes text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_debt_payments_debt
  ON public.debt_payments (debt_id, paid_at DESC);

CREATE INDEX IF NOT EXISTS idx_debt_payments_user
  ON public.debt_payments (user_id);

CREATE OR REPLACE FUNCTION public.trg_debt_payments_validate()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_debt_user_id uuid;
  v_debt_status text;
BEGIN
  SELECT d.user_id, d.status
    INTO v_debt_user_id, v_debt_status
    FROM public.debts d
   WHERE d.id = NEW.debt_id;

  IF v_debt_user_id IS NULL OR v_debt_user_id <> NEW.user_id THEN
    RAISE EXCEPTION 'La deuda no existe o no pertenece al usuario.'
      USING ERRCODE = 'foreign_key_violation';
  END IF;

  IF v_debt_status = 'cancelled' THEN
    RAISE EXCEPTION 'No se pueden registrar pagos en una deuda cancelada.'
      USING ERRCODE = 'check_violation';
  END IF;

  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_debt_payments_validate
  BEFORE INSERT OR UPDATE ON public.debt_payments
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_debt_payments_validate();

CREATE OR REPLACE FUNCTION public.trg_debt_payments_sync_status()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_debt_id uuid;
  v_total_amount numeric(18,4);
  v_current_status text;
  v_paid_total numeric(18,4);
BEGIN
  v_debt_id := COALESCE(NEW.debt_id, OLD.debt_id);

  SELECT d.total_amount, d.status
    INTO v_total_amount, v_current_status
    FROM public.debts d
   WHERE d.id = v_debt_id;

  IF NOT FOUND OR v_current_status = 'cancelled' THEN
    RETURN NULL;
  END IF;

  SELECT COALESCE(SUM(dp.amount), 0)::numeric(18,4)
    INTO v_paid_total
    FROM public.debt_payments dp
    LEFT JOIN public.transactions t ON t.id = dp.transaction_id
   WHERE dp.debt_id = v_debt_id
     AND (dp.transaction_id IS NULL OR t.status = 'posted');

  IF v_paid_total >= v_total_amount AND v_current_status <> 'paid' THEN
    UPDATE public.debts SET status = 'paid' WHERE id = v_debt_id;
  ELSIF v_paid_total < v_total_amount AND v_current_status = 'paid' THEN
    UPDATE public.debts SET status = 'active' WHERE id = v_debt_id;
  END IF;

  RETURN NULL;
END;
$$;

CREATE TRIGGER trg_debt_payments_sync_status
  AFTER INSERT OR UPDATE OR DELETE ON public.debt_payments
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_debt_payments_sync_status();

ALTER TABLE public.debt_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.debt_payments FORCE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.debt_payments FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.debt_payments TO authenticated;
GRANT SELECT, DELETE ON TABLE public.debt_payments TO app_user_purger;

CREATE POLICY debt_payments_select_own ON public.debt_payments
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());

CREATE POLICY debt_payments_insert_own ON public.debt_payments
  FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid());

CREATE POLICY debt_payments_update_own ON public.debt_payments
  FOR UPDATE TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE POLICY debt_payments_delete_own ON public.debt_payments
  FOR DELETE TO authenticated
  USING (user_id = auth.uid());

CREATE POLICY debt_payments_postgres_all ON public.debt_payments
  FOR ALL TO postgres
  USING (true)
  WITH CHECK (true);

CREATE POLICY debt_payments_purger_all ON public.debt_payments
  FOR ALL TO app_user_purger
  USING (true)
  WITH CHECK (true);

-- -----------------------------------------------------------------------------
-- 4. Función de lectura consolidada de deudas (get_debts_overview)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_debts_overview(
  p_currency_code text DEFAULT NULL
)
RETURNS TABLE (
  id uuid,
  name text,
  creditor text,
  currency_id uuid,
  currency_code text,
  currency_symbol text,
  currency_decimal_places integer,
  total_amount numeric(18,4),
  paid_amount numeric(18,4),
  remaining_amount numeric(18,4),
  percentage numeric(7,2),
  installments_count integer,
  payments_count integer,
  due_date date,
  notes text,
  status text,
  created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_user_id uuid;
  v_filter_currency text;
BEGIN
  v_user_id := auth.uid();
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Autenticación requerida.'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  v_filter_currency := NULLIF(btrim(COALESCE(p_currency_code, '')), '');

  RETURN QUERY
  WITH payment_totals AS (
    SELECT
      dp.debt_id,
      COALESCE(SUM(dp.amount), 0)::numeric(18,4) AS paid_sum,
      COUNT(*)::integer AS cnt
    FROM public.debt_payments dp
    LEFT JOIN public.transactions t ON t.id = dp.transaction_id
    WHERE dp.user_id = v_user_id
      AND (dp.transaction_id IS NULL OR t.status = 'posted')
    GROUP BY dp.debt_id
  )
  SELECT
    d.id,
    d.name,
    d.creditor,
    cur.id AS currency_id,
    cur.code AS currency_code,
    cur.symbol AS currency_symbol,
    cur.decimal_places::integer AS currency_decimal_places,
    d.total_amount,
    COALESCE(pt.paid_sum, 0)::numeric(18,4) AS paid_amount,
    GREATEST(0, d.total_amount - COALESCE(pt.paid_sum, 0))::numeric(18,4) AS remaining_amount,
    LEAST(100, round((COALESCE(pt.paid_sum, 0) * 100.0) / d.total_amount, 2))::numeric(7,2) AS percentage,
    d.installments_count,
    COALESCE(pt.cnt, 0)::integer AS payments_count,
    d.due_date,
    d.notes,
    CASE
      WHEN d.status = 'cancelled' THEN 'cancelled'
      WHEN COALESCE(pt.paid_sum, 0) >= d.total_amount THEN 'paid'
      ELSE 'active'
    END AS status,
    d.created_at
  FROM public.debts d
  JOIN public.currencies cur ON cur.id = d.currency_id
  LEFT JOIN payment_totals pt ON pt.debt_id = d.id
  WHERE d.user_id = v_user_id
    AND (v_filter_currency IS NULL OR cur.code = v_filter_currency)
  ORDER BY
    CASE
      WHEN d.status = 'cancelled' THEN 3
      WHEN COALESCE(pt.paid_sum, 0) >= d.total_amount THEN 2
      ELSE 1
    END ASC,
    d.due_date ASC NULLS LAST,
    d.created_at DESC;
END;
$$;

REVOKE ALL ON FUNCTION public.get_debts_overview(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_debts_overview(text) TO authenticated;
