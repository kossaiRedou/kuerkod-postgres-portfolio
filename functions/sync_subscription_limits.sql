-- ============================================================================
-- sync_subscription_limits() — Synchronisation plan ↔ user_limits
-- ============================================================================
-- Appelee par le webhook Stripe apres un changement d'abonnement.
-- Lit les limites du nouveau plan (JSONB) et met a jour user_limits.
--
-- Cas geres :
-- - Upgrade   : les limites augmentent, les compteurs sont conserves
-- - Downgrade : les limites diminuent (les compteurs restent mais seront bloques)
-- - Cancel    : retour aux limites Free
-- ============================================================================

CREATE OR REPLACE FUNCTION sync_subscription_limits(
  p_user_id uuid,
  p_plan_name text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_limits jsonb;
BEGIN
  -- Recuperer les limites du plan cible
  SELECT limits INTO v_limits
  FROM plans
  WHERE name = p_plan_name AND is_active = true;

  IF v_limits IS NULL THEN
    RAISE EXCEPTION 'Plan not found or inactive: %', p_plan_name;
  END IF;

  -- Mise a jour des limites (upsert si la ligne n'existe pas encore)
  INSERT INTO user_limits (
    user_id,
    qr_code_limit,
    dynamic_qr_limit,
    scan_limit_monthly,
    collection_limit,
    organization_limit,
    member_limit,
    bulk_limit,
    can_export,
    can_customize_design,
    can_use_api,
    scan_count_reset_date
  ) VALUES (
    p_user_id,
    (v_limits ->> 'qr_codes')::int,
    (v_limits ->> 'dynamic_qr')::int,
    (v_limits ->> 'scans_monthly')::int,
    (v_limits ->> 'collections')::int,
    (v_limits ->> 'organizations')::int,
    (v_limits ->> 'members')::int,
    (v_limits ->> 'bulk')::int,
    (v_limits ->> 'export')::boolean,
    (v_limits ->> 'custom_design')::boolean,
    (v_limits ->> 'api')::boolean,
    COALESCE(
      (SELECT scan_count_reset_date FROM user_limits WHERE user_id = p_user_id),
      (date_trunc('month', now()) + interval '1 month')::timestamptz
    )
  )
  ON CONFLICT (user_id) DO UPDATE SET
    qr_code_limit      = EXCLUDED.qr_code_limit,
    dynamic_qr_limit   = EXCLUDED.dynamic_qr_limit,
    scan_limit_monthly  = EXCLUDED.scan_limit_monthly,
    collection_limit    = EXCLUDED.collection_limit,
    organization_limit  = EXCLUDED.organization_limit,
    member_limit        = EXCLUDED.member_limit,
    bulk_limit          = EXCLUDED.bulk_limit,
    can_export          = EXCLUDED.can_export,
    can_customize_design = EXCLUDED.can_customize_design,
    can_use_api         = EXCLUDED.can_use_api;
    -- Note : les compteurs *_used ne sont PAS touches (conservation de l'historique)

  -- Mise a jour du user_type dans profiles
  UPDATE profiles
  SET user_type = p_plan_name
  WHERE id = p_user_id;

  -- Audit
  INSERT INTO audit_log (user_id, action, table_name, new_data)
  VALUES (
    p_user_id,
    'PLAN_CHANGE',
    'user_limits',
    jsonb_build_object('plan', p_plan_name, 'limits', v_limits)
  );
END;
$$;

COMMENT ON FUNCTION sync_subscription_limits(uuid, text)
  IS 'Synchronise les quotas user_limits avec le plan Stripe apres changement d''abonnement';
