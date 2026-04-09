-- ============================================================================
-- Fonctions de maintenance automatique (cron jobs)
-- ============================================================================

-- ============================================================================
-- 1. cleanup_expired_invitations() — Nettoyage des invitations expirees
-- ============================================================================
-- Appele par un cron job quotidien (pg_cron ou Vercel Cron).
-- Passe les invitations pending expirees au statut 'expired'.
-- Retourne le nombre d'invitations traitees pour le logging.

CREATE OR REPLACE FUNCTION cleanup_expired_invitations()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  affected int;
BEGIN
  UPDATE invitations
  SET status = 'expired'
  WHERE status = 'pending'
    AND expires_at < now();

  GET DIAGNOSTICS affected = ROW_COUNT;

  -- Log dans audit_log pour tracabilite
  IF affected > 0 THEN
    INSERT INTO audit_log (action, table_name, new_data)
    VALUES (
      'CRON_CLEANUP',
      'invitations',
      jsonb_build_object('expired_count', affected, 'run_at', now())
    );
  END IF;

  RETURN affected;
END;
$$;

COMMENT ON FUNCTION cleanup_expired_invitations()
  IS 'Cron: marque les invitations pending expirees comme expired';

-- ============================================================================
-- 2. reset_monthly_scan_counts() — Reset mensuel des compteurs de scan
-- ============================================================================
-- Appele le 1er de chaque mois par pg_cron.
-- Remet scan_used_monthly a 0 pour tous les utilisateurs dont la date
-- de reset est passee, et avance la prochaine date de reset d'un mois.

CREATE OR REPLACE FUNCTION reset_monthly_scan_counts()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  affected int;
BEGIN
  UPDATE user_limits
  SET
    scan_used_monthly = 0,
    scan_count_reset_date = (date_trunc('month', now()) + interval '1 month')::timestamptz
  WHERE scan_count_reset_date IS NOT NULL
    AND scan_count_reset_date <= now();

  GET DIAGNOSTICS affected = ROW_COUNT;

  IF affected > 0 THEN
    INSERT INTO audit_log (action, table_name, new_data)
    VALUES (
      'CRON_RESET',
      'user_limits',
      jsonb_build_object('reset_count', affected, 'run_at', now())
    );
  END IF;

  RETURN affected;
END;
$$;

COMMENT ON FUNCTION reset_monthly_scan_counts()
  IS 'Cron mensuel: remet scan_used_monthly a 0 et avance la date de reset';

-- ============================================================================
-- 3. cleanup_old_notifications() — Purge des anciennes notifications
-- ============================================================================
-- Supprime les notifications lues de plus de 90 jours
-- et les non-lues de plus de 365 jours.

CREATE OR REPLACE FUNCTION cleanup_old_notifications()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  deleted_read   int;
  deleted_unread int;
BEGIN
  -- Notifications lues > 90 jours
  DELETE FROM notifications
  WHERE is_read = true
    AND created_at < now() - interval '90 days';
  GET DIAGNOSTICS deleted_read = ROW_COUNT;

  -- Notifications non-lues > 365 jours
  DELETE FROM notifications
  WHERE is_read = false
    AND created_at < now() - interval '365 days';
  GET DIAGNOSTICS deleted_unread = ROW_COUNT;

  IF (deleted_read + deleted_unread) > 0 THEN
    INSERT INTO audit_log (action, table_name, new_data)
    VALUES (
      'CRON_CLEANUP',
      'notifications',
      jsonb_build_object(
        'deleted_read', deleted_read,
        'deleted_unread', deleted_unread,
        'run_at', now()
      )
    );
  END IF;

  RETURN deleted_read + deleted_unread;
END;
$$;

COMMENT ON FUNCTION cleanup_old_notifications()
  IS 'Cron: purge les notifications lues (>90j) et non-lues (>365j)';

-- ============================================================================
-- 4. cleanup_revoked_api_keys() — Purge des cles API revoquees
-- ============================================================================

CREATE OR REPLACE FUNCTION cleanup_revoked_api_keys()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  affected int;
BEGIN
  -- Supprime les cles revoquees depuis plus de 30 jours
  DELETE FROM api_keys
  WHERE status = 'revoked'
    AND created_at < now() - interval '30 days';
  GET DIAGNOSTICS affected = ROW_COUNT;

  -- Marque les cles expirees
  UPDATE api_keys
  SET status = 'expired'
  WHERE status = 'active'
    AND expires_at IS NOT NULL
    AND expires_at < now();

  RETURN affected;
END;
$$;

COMMENT ON FUNCTION cleanup_revoked_api_keys()
  IS 'Cron: purge les cles API revoquees et marque les expirees';
