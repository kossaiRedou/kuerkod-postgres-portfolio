-- ============================================================================
-- Monitoring — Requetes de diagnostic et supervision
-- ============================================================================
-- A executer manuellement ou integrer dans un dashboard Grafana/Metabase.
-- Utile pour le debugging en production et l'optimisation continue.
-- ============================================================================

-- ============================================================================
-- 1. Requetes lentes (necessite pg_stat_statements)
-- ============================================================================
-- Prerequis : CREATE EXTENSION IF NOT EXISTS pg_stat_statements;

-- Top 20 requetes les plus lentes (par temps total)
SELECT
  round(total_exec_time::numeric, 2) AS total_ms,
  calls,
  round((mean_exec_time)::numeric, 2) AS avg_ms,
  round((max_exec_time)::numeric, 2) AS max_ms,
  rows,
  left(query, 120) AS query_preview
FROM pg_stat_statements
ORDER BY total_exec_time DESC
LIMIT 20;

-- Top 10 requetes par appels (frequence)
SELECT
  calls,
  round(total_exec_time::numeric, 2) AS total_ms,
  round(mean_exec_time::numeric, 2) AS avg_ms,
  rows,
  left(query, 120) AS query_preview
FROM pg_stat_statements
ORDER BY calls DESC
LIMIT 10;

-- ============================================================================
-- 2. Taille des tables et index
-- ============================================================================

SELECT
  schemaname,
  tablename,
  pg_size_pretty(pg_total_relation_size(schemaname || '.' || tablename)) AS total_size,
  pg_size_pretty(pg_relation_size(schemaname || '.' || tablename)) AS table_size,
  pg_size_pretty(
    pg_total_relation_size(schemaname || '.' || tablename) -
    pg_relation_size(schemaname || '.' || tablename)
  ) AS index_size,
  (SELECT count(*) FROM information_schema.columns c
   WHERE c.table_schema = schemaname AND c.table_name = tablename) AS columns,
  n_live_tup AS estimated_rows
FROM pg_stat_user_tables
WHERE schemaname = 'public'
ORDER BY pg_total_relation_size(schemaname || '.' || tablename) DESC;

-- ============================================================================
-- 3. Index inutilises (candidats a la suppression)
-- ============================================================================

SELECT
  schemaname,
  tablename,
  indexname,
  idx_scan AS times_used,
  pg_size_pretty(pg_relation_size(indexrelid)) AS index_size,
  idx_tup_read,
  idx_tup_fetch
FROM pg_stat_user_indexes
WHERE schemaname = 'public'
  AND idx_scan = 0           -- jamais utilise
  AND indexrelname NOT LIKE '%_pkey'  -- exclure les PKs
  AND indexrelname NOT LIKE '%_key'   -- exclure les UNIQUE
ORDER BY pg_relation_size(indexrelid) DESC;

-- ============================================================================
-- 4. Index manquants (tables avec beaucoup de seq scans)
-- ============================================================================

SELECT
  schemaname,
  relname AS table_name,
  seq_scan,
  seq_tup_read,
  idx_scan,
  CASE WHEN (seq_scan + idx_scan) > 0
    THEN round(100.0 * idx_scan / (seq_scan + idx_scan), 1)
    ELSE 0
  END AS idx_scan_pct,
  n_live_tup AS estimated_rows
FROM pg_stat_user_tables
WHERE schemaname = 'public'
  AND seq_scan > 100          -- au moins 100 seq scans
  AND n_live_tup > 1000       -- tables non triviales
ORDER BY seq_scan DESC;

-- ============================================================================
-- 5. Verrous actifs (debug de locks)
-- ============================================================================

SELECT
  pg_stat_activity.pid,
  pg_stat_activity.usename,
  pg_stat_activity.query_start,
  now() - pg_stat_activity.query_start AS duration,
  pg_stat_activity.state,
  left(pg_stat_activity.query, 100) AS query,
  pg_locks.locktype,
  pg_locks.mode,
  pg_locks.granted
FROM pg_stat_activity
JOIN pg_locks ON pg_stat_activity.pid = pg_locks.pid
WHERE pg_stat_activity.state != 'idle'
  AND pg_locks.granted = false
ORDER BY pg_stat_activity.query_start;

-- ============================================================================
-- 6. Connexions actives par role
-- ============================================================================

SELECT
  usename AS role,
  state,
  count(*) AS connections,
  max(now() - state_change) AS longest_idle
FROM pg_stat_activity
WHERE datname = current_database()
GROUP BY usename, state
ORDER BY connections DESC;

-- ============================================================================
-- 7. Sante du VACUUM / bloat
-- ============================================================================

SELECT
  schemaname,
  relname AS table_name,
  n_live_tup,
  n_dead_tup,
  CASE WHEN n_live_tup > 0
    THEN round(100.0 * n_dead_tup / n_live_tup, 1)
    ELSE 0
  END AS dead_pct,
  last_vacuum,
  last_autovacuum,
  last_analyze,
  last_autoanalyze
FROM pg_stat_user_tables
WHERE schemaname = 'public'
ORDER BY n_dead_tup DESC;

-- ============================================================================
-- 8. Metriques specifiques Kuerkod
-- ============================================================================

-- Nombre de QR codes par plan
SELECT
  p.user_type,
  count(DISTINCT p.id) AS users,
  count(qc.id) AS total_qr_codes,
  COALESCE(sum(qc.scan_count), 0) AS total_scans
FROM profiles p
LEFT JOIN qr_codes qc ON qc.user_id = p.id
GROUP BY p.user_type
ORDER BY total_scans DESC;

-- QR codes les plus scannes (top 20 global)
SELECT
  qc.title,
  qc.content_type,
  qc.scan_count,
  p.name AS owner,
  p.user_type AS plan,
  qc.created_at
FROM qr_codes qc
JOIN profiles p ON p.id = qc.user_id
ORDER BY qc.scan_count DESC
LIMIT 20;

-- Distribution des scans par heure (pattern d'usage)
SELECT
  extract(hour FROM scanned_at) AS hour_of_day,
  count(*) AS scans,
  count(*) FILTER (WHERE device_type = 'mobile') AS mobile,
  count(*) FILTER (WHERE device_type = 'desktop') AS desktop
FROM qr_scans
WHERE scanned_at >= now() - interval '7 days'
GROUP BY hour_of_day
ORDER BY hour_of_day;
