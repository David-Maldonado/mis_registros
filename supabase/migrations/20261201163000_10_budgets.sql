-- =============================================================================
-- Migración 10: Presupuestos mensuales por categoría (budgets) con RLS
--               y función de lectura get_monthly_budget_status
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.budgets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  category_id uuid NOT NULL REFERENCES public.categories(id) ON DELETE CASCADE,
  currency_id uuid NOT NULL REFERENCES public.currencies(id) ON DELETE RESTRICT,
  monthly_limit numeric(18,4) NOT NULL CHECK (monthly_limit > 0),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_budgets_user_category_currency UNIQUE (user_id, category_id, currency_id)
);

CREATE INDEX IF NOT EXISTS idx_budgets_user_currency
  ON public.budgets (user_id, currency_id);

CREATE TRIGGER trg_budgets_set_updated_at
  BEFORE UPDATE ON public.budgets
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

-- Validación de integridad: la categoría debe pertenecer al mismo usuario y ser de gasto
CREATE OR REPLACE FUNCTION public.trg_budgets_validate()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_cat_user_id uuid;
  v_cat_type text;
BEGIN
  IF NEW.monthly_limit IS NULL OR NEW.monthly_limit <= 0 THEN
    RAISE EXCEPTION 'El límite mensual debe ser mayor a cero.'
      USING ERRCODE = 'check_violation';
  END IF;

  SELECT c.user_id, c.type
    INTO v_cat_user_id, v_cat_type
    FROM public.categories c
   WHERE c.id = NEW.category_id;

  IF v_cat_user_id IS NULL OR v_cat_user_id <> NEW.user_id THEN
    RAISE EXCEPTION 'La categoría no existe o no pertenece al usuario.'
      USING ERRCODE = 'foreign_key_violation';
  END IF;

  IF v_cat_type <> 'expense' THEN
    RAISE EXCEPTION 'Solo se pueden crear presupuestos para categorías de gasto.'
      USING ERRCODE = 'check_violation';
  END IF;

  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_budgets_validate
  BEFORE INSERT OR UPDATE ON public.budgets
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_budgets_validate();

-- Seguridad RLS estricta
ALTER TABLE public.budgets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.budgets FORCE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.budgets FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.budgets TO authenticated;

CREATE POLICY budgets_select_own ON public.budgets
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());

CREATE POLICY budgets_insert_own ON public.budgets
  FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid());

CREATE POLICY budgets_update_own ON public.budgets
  FOR UPDATE TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE POLICY budgets_delete_own ON public.budgets
  FOR DELETE TO authenticated
  USING (user_id = auth.uid());

-- Políticas para roles internos (FK checks con FORCE RLS y purga de usuario)
CREATE POLICY budgets_postgres_all ON public.budgets
  FOR ALL TO postgres
  USING (true)
  WITH CHECK (true);

CREATE POLICY budgets_purger_all ON public.budgets
  FOR ALL TO app_user_purger
  USING (true)
  WITH CHECK (true);

GRANT SELECT, DELETE ON TABLE public.budgets TO app_user_purger;

-- Función de lectura: estado de presupuestos del mes comparado contra gastos netos reales
CREATE OR REPLACE FUNCTION public.get_monthly_budget_status(
  p_year integer,
  p_month integer,
  p_currency_code text DEFAULT 'PYG'
)
RETURNS TABLE (
  budget_id uuid,
  category_id uuid,
  category_name text,
  currency_id uuid,
  currency_code text,
  currency_symbol text,
  currency_decimal_places integer,
  monthly_limit numeric(18,4),
  spent_amount numeric(18,4),
  remaining_amount numeric(18,4),
  percentage numeric(7,2),
  status text,
  is_active boolean
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_user_id uuid;
  v_timezone text;
  v_start timestamptz;
  v_end timestamptz;
  v_currency_code text;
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

  IF p_month IS NULL OR p_month < 1 OR p_month > 12 THEN
    RAISE EXCEPTION 'Mes fuera de rango válido (1-12).'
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
  v_start := make_timestamptz(p_year, p_month, 1, 0, 0, 0, v_timezone);
  v_end := (make_timestamp(p_year, p_month, 1, 0, 0, 0) + interval '1 month') AT TIME ZONE v_timezone;

  RETURN QUERY
  WITH month_expenses AS (
    SELECT
      t.category_id,
      GREATEST(
        0,
        COALESCE(
          SUM(
            CASE
              WHEN t.type = 'expense' THEN t.amount
              WHEN t.type = 'refund' THEN -t.amount
              ELSE 0
            END
          ),
          0
        )
      )::numeric(18,4) AS net_spent
    FROM public.transactions t
    JOIN public.currencies cur ON cur.id = t.currency_id
    WHERE t.user_id = v_user_id
      AND t.status = 'posted'
      AND cur.code = v_currency_code
      AND t.occurred_at >= v_start
      AND t.occurred_at < v_end
      AND t.type IN ('expense', 'refund')
    GROUP BY t.category_id
  )
  SELECT
    b.id AS budget_id,
    b.category_id,
    c.name AS category_name,
    cur.id AS currency_id,
    cur.code AS currency_code,
    cur.symbol AS currency_symbol,
    cur.decimal_places::integer AS currency_decimal_places,
    b.monthly_limit,
    COALESCE(me.net_spent, 0)::numeric(18,4) AS spent_amount,
    (b.monthly_limit - COALESCE(me.net_spent, 0))::numeric(18,4) AS remaining_amount,
    round((COALESCE(me.net_spent, 0) * 100.0) / b.monthly_limit, 2)::numeric(7,2) AS percentage,
    CASE
      WHEN COALESCE(me.net_spent, 0) >= b.monthly_limit THEN 'exceeded'
      WHEN (COALESCE(me.net_spent, 0) * 100.0) / b.monthly_limit >= 80 THEN 'warning'
      ELSE 'ok'
    END AS status,
    b.is_active
  FROM public.budgets b
  JOIN public.categories c ON c.id = b.category_id
  JOIN public.currencies cur ON cur.id = b.currency_id
  LEFT JOIN month_expenses me ON me.category_id = b.category_id
  WHERE b.user_id = v_user_id
    AND cur.code = v_currency_code
  ORDER BY
    b.is_active DESC,
    round((COALESCE(me.net_spent, 0) * 100.0) / b.monthly_limit, 2) DESC,
    c.name ASC;
END;
$$;

REVOKE ALL ON FUNCTION public.get_monthly_budget_status(integer, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_monthly_budget_status(integer, integer, text) TO authenticated;
