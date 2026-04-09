-- ============================================================================
-- get_user_analytics() — Dashboard analytics agrege pour un utilisateur
-- ============================================================================
-- Retourne les metriques cles en un seul appel RPC Supabase :
-- total QR codes, total scans, scans aujourd'hui, scans cette semaine,
-- top 5 QR codes, repartition par device, top pays.
--
-- Avantage : un seul round-trip reseau au lieu de 6+ requetes separees.
-- Securite : filtrage par p_user_id (valide cote serveur via auth.uid()).
-- ============================================================================

CREATE OR REPLACE FUNCTION get_user_analytics(p_user_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  result jsonb;
  v_total_qr      int;
  v_total_scans   bigint;
  v_scans_today   bigint;
  v_scans_week    bigint;
  v_top_qr        jsonb;
  v_devices       jsonb;
  v_countries     jsonb;
  v_daily_scans   jsonb;
BEGIN
  -- Verification : l'appelant ne peut voir que ses propres donnees
  IF p_user_id != auth.uid() THEN
    RAISE EXCEPTION 'Unauthorized: cannot access analytics for another user';
  END IF;

  -- Nombre total de QR codes
  SELECT count(*) INTO v_total_qr
  FROM qr_codes WHERE user_id = p_user_id;

  -- Total de scans (somme des compteurs denormalises)
  SELECT COALESCE(sum(scan_count), 0) INTO v_total_scans
  FROM qr_codes WHERE user_id = p_user_id;

  -- Scans aujourd'hui
  SELECT count(*) INTO v_scans_today
  FROM qr_scans qs
  JOIN qr_codes qc ON qc.id = qs.qr_code_id
  WHERE qc.user_id = p_user_id
    AND qs.scanned_at >= date_trunc('day', now());

  -- Scans cette semaine
  SELECT count(*) INTO v_scans_week
  FROM qr_scans qs
  JOIN qr_codes qc ON qc.id = qs.qr_code_id
  WHERE qc.user_id = p_user_id
    AND qs.scanned_at >= date_trunc('week', now());

  -- Top 5 QR codes par nombre de scans
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_top_qr
  FROM (
    SELECT id, title, short_url, scan_count, content_type
    FROM qr_codes
    WHERE user_id = p_user_id
    ORDER BY scan_count DESC
    LIMIT 5
  ) t;

  -- Repartition par type de device (30 derniers jours)
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_devices
  FROM (
    SELECT
      COALESCE(qs.device_type, 'unknown') AS device,
      count(*) AS count
    FROM qr_scans qs
    JOIN qr_codes qc ON qc.id = qs.qr_code_id
    WHERE qc.user_id = p_user_id
      AND qs.scanned_at >= now() - interval '30 days'
    GROUP BY qs.device_type
    ORDER BY count DESC
    LIMIT 10
  ) t;

  -- Top 10 pays (30 derniers jours)
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_countries
  FROM (
    SELECT
      COALESCE(qs.country, 'Unknown') AS country,
      count(*) AS count
    FROM qr_scans qs
    JOIN qr_codes qc ON qc.id = qs.qr_code_id
    WHERE qc.user_id = p_user_id
      AND qs.scanned_at >= now() - interval '30 days'
    GROUP BY qs.country
    ORDER BY count DESC
    LIMIT 10
  ) t;

  -- Scans par jour (7 derniers jours) pour le graphique
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_daily_scans
  FROM (
    SELECT
      d::date AS date,
      count(qs.id) AS scans
    FROM generate_series(
      (now() - interval '6 days')::date,
      now()::date,
      '1 day'
    ) AS d
    LEFT JOIN qr_scans qs ON qs.scanned_at::date = d::date
      AND qs.qr_code_id IN (
        SELECT id FROM qr_codes WHERE user_id = p_user_id
      )
    GROUP BY d::date
    ORDER BY d::date
  ) t;

  -- Assemblage du resultat
  result := jsonb_build_object(
    'total_qr_codes',  v_total_qr,
    'total_scans',     v_total_scans,
    'scans_today',     v_scans_today,
    'scans_this_week', v_scans_week,
    'top_qr_codes',    v_top_qr,
    'devices',         v_devices,
    'countries',       v_countries,
    'daily_scans',     v_daily_scans
  );

  RETURN result;
END;
$$;

COMMENT ON FUNCTION get_user_analytics(uuid)
  IS 'Retourne les metriques analytics agregees pour un utilisateur (1 appel RPC)';
