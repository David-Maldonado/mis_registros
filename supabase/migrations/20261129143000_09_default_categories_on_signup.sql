-- =============================================================================
-- Migración 09: Categorías por defecto al registrarse un usuario nuevo
-- + backfill seguro para usuarios existentes que aún tienen 0 categorías.
-- =============================================================================

CREATE OR REPLACE FUNCTION public._seed_default_categories_for_user(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
  -- Idempotente: solo inserta las que todavía no existan para este usuario
  INSERT INTO public.categories (user_id, name, type, parent_id, is_active)
  SELECT p_user_id, v.name, v.type, NULL, true
  FROM (
    VALUES
      ('Supermercado', 'expense'),
      ('Comida', 'expense'),
      ('Transporte', 'expense'),
      ('Combustible', 'expense'),
      ('Alquiler', 'expense'),
      ('Servicios', 'expense'),
      ('Salud', 'expense'),
      ('Ocio', 'expense'),
      ('Salario', 'income'),
      ('Ventas', 'income'),
      ('Otros ingresos', 'income')
  ) AS v(name, type)
  WHERE NOT EXISTS (
    SELECT 1
      FROM public.categories c
     WHERE c.user_id = p_user_id
       AND c.type = v.type
       AND lower(c.name) = lower(v.name)
  );
END;
$$;

REVOKE ALL ON FUNCTION public._seed_default_categories_for_user(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_default_currency_id uuid;
  v_display_name text;
BEGIN
  SELECT c.id
    INTO v_default_currency_id
    FROM public.currencies c
   WHERE c.code = 'PYG'
   LIMIT 1;

  IF v_default_currency_id IS NULL THEN
    RAISE EXCEPTION 'La moneda por defecto (PYG) no existe en public.currencies.'
      USING ERRCODE = 'foreign_key_violation';
  END IF;

  v_display_name := NULLIF(btrim(NEW.raw_user_meta_data ->> 'display_name'), '');

  INSERT INTO public.profiles (
    id,
    display_name,
    default_currency_id,
    timezone
  )
  VALUES (
    NEW.id,
    v_display_name,
    v_default_currency_id,
    'America/Asuncion'
  )
  ON CONFLICT (id) DO NOTHING;

  PERFORM public._seed_default_categories_for_user(NEW.id);

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;

-- Backfill seguro: solo poblar usuarios existentes que todavía tienen 0 categorías
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.id
      FROM public.profiles p
     WHERE NOT EXISTS (
       SELECT 1 FROM public.categories c WHERE c.user_id = p.id
     )
  LOOP
    PERFORM public._seed_default_categories_for_user(r.id);
  END LOOP;
END;
$$;
