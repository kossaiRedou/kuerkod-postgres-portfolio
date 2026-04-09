-- ============================================================================
-- Table Stats — Vue consolidee pour dashboard d'administration
-- ============================================================================

-- ============================================================================
-- 1. Vue : v_table_overview — Resume de toutes les tables du schema
-- ============================================================================

CREATE OR REPLACE VIEW v_table_overview AS
SELECT
  t.tablename AS table_name,
  pg_size_pretty(pg_total_relation_size('public.' || t.tablename)) AS total_size,
  pg_size_pretty(pg_relation_size('public.' || t.tablename)) AS data_size,
  (SELECT count(*) FROM pg_indexes i
   WHERE i.schemaname = 'public' AND i.tablename = t.tablename) AS index_count,
  s.n_live_tup AS row_estimate,
  s.n_dead_tup AS dead_rows,
  s.last_autovacuum,
  -- RLS active ?
  c.relrowsecurity AS rls_enabled,
  -- Nombre de policies
  (SELECT count(*) FROM pg_policies p
   WHERE p.schemaname = 'public' AND p.tablename = t.tablename) AS policy_count
FROM pg_tables t
JOIN pg_stat_user_tables s ON s.relname = t.tablename AND s.schemaname = 'public'
JOIN pg_class c ON c.relname = t.tablename AND c.relnamespace = 'public'::regnamespace
WHERE t.schemaname = 'public'
ORDER BY pg_total_relation_size('public.' || t.tablename) DESC;

COMMENT ON VIEW v_table_overview
  IS 'Resume de toutes les tables : taille, index, RLS, policies, vacuum';

-- ============================================================================
-- 2. Vue : v_index_efficiency — Efficacite des index
-- ============================================================================

CREATE OR REPLACE VIEW v_index_efficiency AS
SELECT
  indexrelname AS index_name,
  relname AS table_name,
  idx_scan AS scans,
  idx_tup_read AS tuples_read,
  idx_tup_fetch AS tuples_fetched,
  pg_size_pretty(pg_relation_size(indexrelid)) AS size,
  CASE
    WHEN idx_scan = 0 THEN 'UNUSED'
    WHEN idx_scan < 10 THEN 'RARELY_USED'
    WHEN idx_scan < 1000 THEN 'MODERATE'
    ELSE 'ACTIVE'
  END AS usage_status
FROM pg_stat_user_indexes
WHERE schemaname = 'public'
ORDER BY
  CASE
    WHEN idx_scan = 0 THEN 0
    WHEN idx_scan < 10 THEN 1
    WHEN idx_scan < 1000 THEN 2
    ELSE 3
  END,
  pg_relation_size(indexrelid) DESC;

COMMENT ON VIEW v_index_efficiency
  IS 'Classement des index par frequence d''utilisation et taille';

-- ============================================================================
-- 3. Vue : v_rls_matrix — Matrice RLS pour audit de securite
-- ============================================================================

CREATE OR REPLACE VIEW v_rls_matrix AS
SELECT
  tablename AS table_name,
  policyname AS policy_name,
  permissive,
  roles,
  cmd AS operation,
  left(qual::text, 80) AS using_clause,
  left(with_check::text, 80) AS with_check_clause
FROM pg_policies
WHERE schemaname = 'public'
ORDER BY tablename, cmd, policyname;

COMMENT ON VIEW v_rls_matrix
  IS 'Liste complete des policies RLS par table — pour audit de securite';

-- ============================================================================
-- 4. Fonction : get_database_health() — Check de sante global
-- ============================================================================

CREATE OR REPLACE FUNCTION get_database_health()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  result jsonb;
BEGIN
  SELECT jsonb_build_object(
    'database_size', pg_size_pretty(pg_database_size(current_database())),
    'total_tables', (SELECT count(*) FROM pg_tables WHERE schemaname = 'public'),
    'total_indexes', (SELECT count(*) FROM pg_indexes WHERE schemaname = 'public'),
    'total_functions', (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON p.pronamespace = n.oid WHERE n.nspname = 'public'),
    'rls_enabled_tables', (SELECT count(*) FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relrowsecurity = true),
    'total_policies', (SELECT count(*) FROM pg_policies WHERE schemaname = 'public'),
    'active_connections', (SELECT count(*) FROM pg_stat_activity WHERE datname = current_database()),
    'unused_indexes', (SELECT count(*) FROM pg_stat_user_indexes WHERE schemaname = 'public' AND idx_scan = 0 AND indexrelname NOT LIKE '%_pkey'),
    'tables_needing_vacuum', (
      SELECT count(*) FROM pg_stat_user_tables
      WHERE schemaname = 'public' AND n_dead_tup > n_live_tup * 0.1
    ),
    'checked_at', now()
  ) INTO result;

  RETURN result;
END;
$$;

COMMENT ON FUNCTION get_database_health()
  IS 'Retourne un JSON de sante globale de la base (admin dashboard)';
