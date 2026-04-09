-- ============================================================================
-- Vues materialisees — Cache d'agregation pour les dashboards
-- ============================================================================
-- Les dashboards necessitent des agregations couteuses sur qr_scans.
-- Les vues materialisees pre-calculent ces resultats et sont rafraichies
-- periodiquement (cron) pour eviter les requetes lourdes en temps reel.
--
-- Trade-off : donnees legerement differees (5-15 min) vs performance.
-- ============================================================================

-- ============================================================================
-- 1. mv_daily_scan_stats — Statistiques journalieres par QR code
-- ============================================================================
-- Utilisee par : page stats par QR, graphique temporel, comparaison periodes.

CREATE MATERIALIZED VIEW mv_daily_scan_stats AS
SELECT
  qs.qr_code_id,
  qc.user_id,
  qs.scanned_at::date                    AS scan_date,
  count(*)                                AS total_scans,
  count(*) FILTER (WHERE qs.is_unique)    AS unique_scans,
  count(DISTINCT qs.country)              AS distinct_countries,
  -- Repartition device (top 3 embarque)
  mode() WITHIN GROUP (ORDER BY qs.device_type) AS top_device,
  mode() WITHIN GROUP (ORDER BY qs.browser)     AS top_browser,
  mode() WITHIN GROUP (ORDER BY qs.country)     AS top_country
FROM qr_scans qs
JOIN qr_codes qc ON qc.id = qs.qr_code_id
GROUP BY qs.qr_code_id, qc.user_id, qs.scanned_at::date
WITH NO DATA;  -- Peuplee au premier REFRESH

-- Index pour les lookups rapides
CREATE UNIQUE INDEX idx_mv_daily_stats_pk
  ON mv_daily_scan_stats (qr_code_id, scan_date);

CREATE INDEX idx_mv_daily_stats_user_date
  ON mv_daily_scan_stats (user_id, scan_date DESC);

-- ============================================================================
-- 2. mv_user_dashboard_stats — Metriques globales par utilisateur
-- ============================================================================
-- Utilisee par : dashboard principal (4 stat cards).
-- Evite de compter les QR et scans a chaque chargement de page.

CREATE MATERIALIZED VIEW mv_user_dashboard_stats AS
SELECT
  p.id                                    AS user_id,
  count(DISTINCT qc.id)                   AS total_qr_codes,
  count(DISTINCT qc.id) FILTER (WHERE qc.is_dynamic) AS dynamic_qr_codes,
  COALESCE(sum(qc.scan_count), 0)         AS total_scans,
  count(DISTINCT col.id)                  AS total_collections,
  -- Scans des 30 derniers jours
  (
    SELECT count(*)
    FROM qr_scans qs2
    JOIN qr_codes qc2 ON qc2.id = qs2.qr_code_id
    WHERE qc2.user_id = p.id
      AND qs2.scanned_at >= now() - interval '30 days'
  ) AS scans_last_30_days,
  -- Tendance (comparaison 30j vs 30j precedents)
  (
    SELECT count(*)
    FROM qr_scans qs3
    JOIN qr_codes qc3 ON qc3.id = qs3.qr_code_id
    WHERE qc3.user_id = p.id
      AND qs3.scanned_at >= now() - interval '60 days'
      AND qs3.scanned_at < now() - interval '30 days'
  ) AS scans_prev_30_days
FROM profiles p
LEFT JOIN qr_codes qc ON qc.user_id = p.id
LEFT JOIN qr_collections col ON col.user_id = p.id
GROUP BY p.id
WITH NO DATA;

CREATE UNIQUE INDEX idx_mv_user_dashboard_pk
  ON mv_user_dashboard_stats (user_id);

-- ============================================================================
-- 3. mv_top_countries — Top pays global (admin analytics)
-- ============================================================================

CREATE MATERIALIZED VIEW mv_top_countries AS
SELECT
  COALESCE(country, 'Unknown') AS country,
  count(*)                      AS scan_count,
  count(DISTINCT qr_code_id)   AS qr_codes_scanned,
  count(*) FILTER (WHERE is_unique) AS unique_scans
FROM qr_scans
WHERE scanned_at >= now() - interval '90 days'
GROUP BY country
ORDER BY scan_count DESC
LIMIT 50
WITH NO DATA;

CREATE UNIQUE INDEX idx_mv_top_countries_pk
  ON mv_top_countries (country);

-- ============================================================================
-- 4. Fonction de rafraichissement concurrentiel
-- ============================================================================
-- CONCURRENTLY permet le refresh sans bloquer les lectures.
-- Necessite un index UNIQUE sur chaque vue materialisee.

CREATE OR REPLACE FUNCTION refresh_materialized_views()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  REFRESH MATERIALIZED VIEW CONCURRENTLY mv_daily_scan_stats;
  REFRESH MATERIALIZED VIEW CONCURRENTLY mv_user_dashboard_stats;
  REFRESH MATERIALIZED VIEW CONCURRENTLY mv_top_countries;

  -- Log du refresh pour monitoring
  INSERT INTO audit_log (action, table_name, new_data)
  VALUES (
    'MV_REFRESH',
    'materialized_views',
    jsonb_build_object('refreshed_at', now(), 'views', ARRAY[
      'mv_daily_scan_stats',
      'mv_user_dashboard_stats',
      'mv_top_countries'
    ])
  );
END;
$$;

COMMENT ON FUNCTION refresh_materialized_views()
  IS 'Rafraichit toutes les vues materialisees (CONCURRENTLY, sans lock)';

-- ============================================================================
-- 5. Schedule pg_cron (reference)
-- ============================================================================
-- A executer une fois en production :
--
-- SELECT cron.schedule(
--   'refresh-materialized-views',
--   '*/15 * * * *',  -- toutes les 15 minutes
--   $$SELECT refresh_materialized_views()$$
-- );
