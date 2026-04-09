-- ============================================================================
-- search_qr_codes() — Recherche full-text avec filtres et pagination
-- ============================================================================
-- Exploite pg_trgm pour la recherche floue sur le titre et le contenu.
-- Supporte les filtres par type de contenu, statut dynamique, et plage de dates.
-- Retourne les resultats pagines avec le total pour la pagination cote client.
--
-- Utilisation depuis Supabase :
--   const { data } = await supabase.rpc('search_qr_codes', {
--     p_user_id: user.id,
--     p_query: 'marketing',
--     p_content_type: 'url',
--     p_limit: 20,
--     p_offset: 0
--   })
-- ============================================================================

CREATE OR REPLACE FUNCTION search_qr_codes(
  p_user_id       uuid,
  p_query         text     DEFAULT NULL,
  p_content_type  text     DEFAULT NULL,
  p_is_dynamic    boolean  DEFAULT NULL,
  p_date_from     timestamptz DEFAULT NULL,
  p_date_to       timestamptz DEFAULT NULL,
  p_limit         int      DEFAULT 20,
  p_offset        int      DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_results jsonb;
  v_total   bigint;
BEGIN
  -- Verification d'autorisation
  IF p_user_id != auth.uid() THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  -- Compter le total (pour la pagination)
  SELECT count(*) INTO v_total
  FROM qr_codes
  WHERE user_id = p_user_id
    AND (p_query IS NULL OR (
      title % p_query                        -- similarite trigram sur titre
      OR content ILIKE '%' || p_query || '%' -- recherche partielle sur contenu
    ))
    AND (p_content_type IS NULL OR content_type = p_content_type)
    AND (p_is_dynamic IS NULL OR is_dynamic = p_is_dynamic)
    AND (p_date_from IS NULL OR created_at >= p_date_from)
    AND (p_date_to IS NULL OR created_at <= p_date_to);

  -- Resultats pagines
  SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_results
  FROM (
    SELECT
      qc.id,
      qc.title,
      qc.content,
      qc.content_type,
      qc.short_url,
      qc.is_dynamic,
      qc.is_active,
      qc.scan_count,
      qc.image_url,
      qc.created_at,
      -- Score de pertinence (si recherche active)
      CASE
        WHEN p_query IS NOT NULL THEN similarity(COALESCE(qc.title, ''), p_query)
        ELSE 1.0
      END AS relevance
    FROM qr_codes qc
    WHERE qc.user_id = p_user_id
      AND (p_query IS NULL OR (
        qc.title % p_query
        OR qc.content ILIKE '%' || p_query || '%'
      ))
      AND (p_content_type IS NULL OR qc.content_type = p_content_type)
      AND (p_is_dynamic IS NULL OR qc.is_dynamic = p_is_dynamic)
      AND (p_date_from IS NULL OR qc.created_at >= p_date_from)
      AND (p_date_to IS NULL OR qc.created_at <= p_date_to)
    ORDER BY
      CASE
        WHEN p_query IS NOT NULL THEN similarity(COALESCE(qc.title, ''), p_query)
        ELSE 0
      END DESC,
      qc.created_at DESC
    LIMIT p_limit
    OFFSET p_offset
  ) t;

  RETURN jsonb_build_object(
    'data',  v_results,
    'total', v_total,
    'limit', p_limit,
    'offset', p_offset
  );
END;
$$;

COMMENT ON FUNCTION search_qr_codes(uuid, text, text, boolean, timestamptz, timestamptz, int, int)
  IS 'Recherche QR codes avec filtres, tri par pertinence (pg_trgm) et pagination';
