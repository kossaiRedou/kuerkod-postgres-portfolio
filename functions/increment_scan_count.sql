-- ============================================================================
-- increment_scan_count() — Mise a jour atomique des compteurs de scan
-- ============================================================================
-- Declenchee par un INSERT sur qr_scans (trigger on_scan_recorded).
-- Met a jour deux compteurs en une seule transaction :
-- 1. qr_codes.scan_count — total de scans pour ce QR
-- 2. user_limits.scan_used_monthly — quota mensuel de l'utilisateur
--
-- Performance : deux UPDATE cibles par PK/index, pas de full scan.
-- Concurrence : UPDATE atomique (pas de race condition sur le compteur).
-- ============================================================================

CREATE OR REPLACE FUNCTION increment_scan_count()
RETURNS TRIGGER AS $$
BEGIN
  -- 1. Increment atomique du compteur total sur le QR code
  UPDATE qr_codes
  SET scan_count = scan_count + 1
  WHERE id = NEW.qr_code_id;

  -- 2. Increment du compteur mensuel de l'utilisateur proprietaire
  UPDATE user_limits ul
  SET scan_used_monthly = scan_used_monthly + 1
  FROM qr_codes qc
  WHERE qc.id = NEW.qr_code_id
    AND ul.user_id = qc.user_id;

  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION increment_scan_count()
  IS 'Trigger function : incremente scan_count (QR) et scan_used_monthly (user) a chaque scan';
