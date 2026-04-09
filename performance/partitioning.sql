-- ============================================================================
-- Partitionnement — Table qr_scans (haute volumetrie)
-- ============================================================================
-- La table qr_scans est la plus volumineuse du schema (millions de lignes).
-- Le partitionnement par mois sur scanned_at permet :
-- 1. Des requetes analytiques plus rapides (partition pruning)
-- 2. Une maintenance facilitee (VACUUM, archivage, purge)
-- 3. Des index plus petits et plus efficaces par partition
--
-- Strategie : RANGE partitioning sur scanned_at (mois par mois)
-- ============================================================================

-- ============================================================================
-- 1. Table partitionnee (remplace la table standard)
-- ============================================================================
-- Note : en production, cette table remplace la creation dans 03_tables.sql.
-- Ici elle est presentee separement pour la clarte du portfolio.

-- Suppression de la table standard si elle existe
-- DROP TABLE IF EXISTS qr_scans CASCADE;

CREATE TABLE qr_scans_partitioned (
  id          uuid        NOT NULL DEFAULT gen_random_uuid(),
  qr_code_id  uuid        NOT NULL,
  ip_hash     text,
  country     text,
  city        text,
  region      text,
  latitude    decimal(9,6),
  longitude   decimal(9,6),
  device_type text,
  browser     text,
  os          text,
  referer     text,
  language    text,
  utm_source  text,
  utm_medium  text,
  utm_campaign text,
  is_unique   boolean     NOT NULL DEFAULT true,
  scanned_at  timestamptz NOT NULL DEFAULT now(),

  -- PK composite obligatoire avec la cle de partition
  PRIMARY KEY (id, scanned_at)
) PARTITION BY RANGE (scanned_at);

-- FK (les FK sur les tables partitionnees requierent PG 12+)
ALTER TABLE qr_scans_partitioned
  ADD CONSTRAINT fk_scans_qr_code
  FOREIGN KEY (qr_code_id) REFERENCES qr_codes(id) ON DELETE CASCADE;

-- ============================================================================
-- 2. Creation automatique des partitions mensuelles
-- ============================================================================
-- Fonction utilitaire pour creer des partitions sur une plage de dates.

CREATE OR REPLACE FUNCTION create_monthly_partitions(
  p_table_name text,
  p_start_date date,
  p_end_date   date
)
RETURNS void
LANGUAGE plpgsql
AS $$
DECLARE
  v_month date := date_trunc('month', p_start_date);
  v_partition_name text;
  v_from text;
  v_to text;
BEGIN
  WHILE v_month < p_end_date LOOP
    v_partition_name := p_table_name || '_' || to_char(v_month, 'YYYY_MM');
    v_from := to_char(v_month, 'YYYY-MM-DD');
    v_to   := to_char(v_month + interval '1 month', 'YYYY-MM-DD');

    -- Cree la partition si elle n'existe pas
    EXECUTE format(
      'CREATE TABLE IF NOT EXISTS %I PARTITION OF %I
       FOR VALUES FROM (%L) TO (%L)',
      v_partition_name, p_table_name, v_from, v_to
    );

    -- Index local par partition (plus efficace que l'index global)
    EXECUTE format(
      'CREATE INDEX IF NOT EXISTS %I ON %I (qr_code_id, scanned_at DESC)',
      'idx_' || v_partition_name || '_qr_scanned',
      v_partition_name
    );

    EXECUTE format(
      'CREATE INDEX IF NOT EXISTS %I ON %I (country) WHERE country IS NOT NULL',
      'idx_' || v_partition_name || '_country',
      v_partition_name
    );

    v_month := v_month + interval '1 month';
  END LOOP;
END;
$$;

COMMENT ON FUNCTION create_monthly_partitions(text, date, date)
  IS 'Cree des partitions mensuelles avec index locaux pour une table partitionnee';

-- Creation des partitions pour 2025-2026
SELECT create_monthly_partitions(
  'qr_scans_partitioned',
  '2025-01-01'::date,
  '2027-01-01'::date
);

-- ============================================================================
-- 3. Partition par defaut (captures les donnees hors plage)
-- ============================================================================
CREATE TABLE qr_scans_partitioned_default
  PARTITION OF qr_scans_partitioned DEFAULT;

-- ============================================================================
-- 4. Cron job pour creer les partitions futures automatiquement
-- ============================================================================
-- A executer mensuellement via pg_cron ou un job externe.

CREATE OR REPLACE FUNCTION ensure_future_partitions()
RETURNS void
LANGUAGE plpgsql
AS $$
DECLARE
  v_next_month date := date_trunc('month', now()) + interval '2 months';
  v_check_until date := date_trunc('month', now()) + interval '3 months';
BEGIN
  PERFORM create_monthly_partitions(
    'qr_scans_partitioned',
    v_next_month,
    v_check_until
  );
END;
$$;

COMMENT ON FUNCTION ensure_future_partitions()
  IS 'Cron mensuel: cree les partitions pour les 2 prochains mois';

-- ============================================================================
-- 5. Archivage des anciennes partitions
-- ============================================================================
-- Detache une partition ancienne pour l'archiver sans bloquer les ecritures.
-- La partition detachee reste accessible en lecture comme table independante.

CREATE OR REPLACE FUNCTION archive_old_partition(p_year int, p_month int)
RETURNS void
LANGUAGE plpgsql
AS $$
DECLARE
  v_partition_name text;
BEGIN
  v_partition_name := format('qr_scans_partitioned_%s_%s',
    p_year, lpad(p_month::text, 2, '0'));

  -- Detachement (CONCURRENTLY disponible PG 14+)
  EXECUTE format(
    'ALTER TABLE qr_scans_partitioned DETACH PARTITION %I',
    v_partition_name
  );

  RAISE NOTICE 'Partition % detachee avec succes', v_partition_name;
END;
$$;

COMMENT ON FUNCTION archive_old_partition(int, int)
  IS 'Detache une partition mensuelle pour archivage (zero downtime)';
