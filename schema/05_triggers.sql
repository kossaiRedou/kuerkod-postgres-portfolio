-- ============================================================================
-- Triggers et fonctions associees
-- ============================================================================
-- Les triggers sont regroupes en 3 categories :
-- 1. Maintenance automatique (updated_at)
-- 2. Cycle de vie utilisateur (creation profil, limites)
-- 3. Logique metier (compteurs, audit)
-- ============================================================================

-- ============================================================================
-- 1. MAINTENANCE — updated_at automatique
-- ============================================================================
-- Fonction generique reutilisee par tous les triggers updated_at.

CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION update_updated_at()
  IS 'Met a jour updated_at a chaque UPDATE — utilise par tous les triggers de maintenance';

-- Application sur chaque table ayant un champ updated_at
CREATE TRIGGER trg_profiles_updated_at
  BEFORE UPDATE ON profiles
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER trg_subscriptions_updated_at
  BEFORE UPDATE ON subscriptions
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER trg_user_limits_updated_at
  BEFORE UPDATE ON user_limits
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER trg_qr_codes_updated_at
  BEFORE UPDATE ON qr_codes
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER trg_qr_collections_updated_at
  BEFORE UPDATE ON qr_collections
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER trg_organizations_updated_at
  BEFORE UPDATE ON organizations
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER trg_settings_updated_at
  BEFORE UPDATE ON settings
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

-- ============================================================================
-- 2. CYCLE DE VIE UTILISATEUR
-- ============================================================================

-- -------------------------------------------------------
-- 2a. Creation automatique du profil a l'inscription
-- -------------------------------------------------------
-- Declenche apres INSERT dans auth.users (systeme Supabase Auth).
-- Extrait le nom et l'avatar des metadonnees OAuth.

CREATE OR REPLACE FUNCTION handle_new_user()
RETURNS TRIGGER AS $$
BEGIN
  INSERT INTO public.profiles (id, name, avatar_url)
  VALUES (
    NEW.id,
    COALESCE(
      NEW.raw_user_meta_data ->> 'full_name',
      NEW.raw_user_meta_data ->> 'name'
    ),
    NEW.raw_user_meta_data ->> 'avatar_url'
  );
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION handle_new_user()
  IS 'Cree un profil automatiquement lors de l''inscription via auth.users';

CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION handle_new_user();

-- -------------------------------------------------------
-- 2b. Initialisation des limites utilisateur (plan Free)
-- -------------------------------------------------------
-- Apres creation du profil, on insere une ligne user_limits
-- avec les quotas par defaut du plan Free.

CREATE OR REPLACE FUNCTION handle_new_profile()
RETURNS TRIGGER AS $$
BEGIN
  INSERT INTO public.user_limits (
    user_id,
    qr_code_limit, dynamic_qr_limit, scan_limit_monthly,
    collection_limit, organization_limit, member_limit, bulk_limit,
    can_export, can_customize_design, can_use_api,
    scan_count_reset_date
  ) VALUES (
    NEW.id,
    5,    -- qr_code_limit (Free)
    0,    -- dynamic_qr_limit
    100,  -- scan_limit_monthly
    1,    -- collection_limit
    0,    -- organization_limit
    0,    -- member_limit
    0,    -- bulk_limit
    false, false, false,
    (date_trunc('month', now()) + interval '1 month')::timestamptz
  );
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION handle_new_profile()
  IS 'Initialise les quotas Free a la creation du profil';

CREATE TRIGGER on_profile_created
  AFTER INSERT ON profiles
  FOR EACH ROW EXECUTE FUNCTION handle_new_profile();

-- ============================================================================
-- 3. LOGIQUE METIER
-- ============================================================================

-- -------------------------------------------------------
-- 3a. Increment du compteur qr_code_used a la creation d'un QR
-- -------------------------------------------------------

CREATE OR REPLACE FUNCTION increment_qr_code_used()
RETURNS TRIGGER AS $$
BEGIN
  UPDATE user_limits
  SET qr_code_used = qr_code_used + 1
  WHERE user_id = NEW.user_id;

  -- Increment le compteur dynamique si applicable
  IF NEW.is_dynamic THEN
    UPDATE user_limits
    SET dynamic_qr_used = dynamic_qr_used + 1
    WHERE user_id = NEW.user_id;
  END IF;

  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION increment_qr_code_used()
  IS 'Incremente le compteur d''usage QR a chaque creation';

CREATE TRIGGER on_qr_code_created
  AFTER INSERT ON qr_codes
  FOR EACH ROW EXECUTE FUNCTION increment_qr_code_used();

-- -------------------------------------------------------
-- 3b. Decrement du compteur a la suppression d'un QR
-- -------------------------------------------------------

CREATE OR REPLACE FUNCTION decrement_qr_code_used()
RETURNS TRIGGER AS $$
BEGIN
  UPDATE user_limits
  SET qr_code_used = GREATEST(qr_code_used - 1, 0)
  WHERE user_id = OLD.user_id;

  IF OLD.is_dynamic THEN
    UPDATE user_limits
    SET dynamic_qr_used = GREATEST(dynamic_qr_used - 1, 0)
    WHERE user_id = OLD.user_id;
  END IF;

  RETURN OLD;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE TRIGGER on_qr_code_deleted
  AFTER DELETE ON qr_codes
  FOR EACH ROW EXECUTE FUNCTION decrement_qr_code_used();

-- -------------------------------------------------------
-- 3c. Increment du compteur de collections
-- -------------------------------------------------------

CREATE OR REPLACE FUNCTION increment_collection_used()
RETURNS TRIGGER AS $$
BEGIN
  UPDATE user_limits
  SET collection_used = collection_used + 1
  WHERE user_id = NEW.user_id;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE TRIGGER on_collection_created
  AFTER INSERT ON qr_collections
  FOR EACH ROW EXECUTE FUNCTION increment_collection_used();

CREATE OR REPLACE FUNCTION decrement_collection_used()
RETURNS TRIGGER AS $$
BEGIN
  UPDATE user_limits
  SET collection_used = GREATEST(collection_used - 1, 0)
  WHERE user_id = OLD.user_id;
  RETURN OLD;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE TRIGGER on_collection_deleted
  AFTER DELETE ON qr_collections
  FOR EACH ROW EXECUTE FUNCTION decrement_collection_used();

-- -------------------------------------------------------
-- 3d. Mise a jour scan_count sur qr_codes a chaque scan
-- -------------------------------------------------------

CREATE OR REPLACE FUNCTION increment_scan_count()
RETURNS TRIGGER AS $$
BEGIN
  -- Increment atomique du compteur sur le QR code
  UPDATE qr_codes
  SET scan_count = scan_count + 1
  WHERE id = NEW.qr_code_id;

  -- Increment du compteur mensuel de l'utilisateur
  UPDATE user_limits ul
  SET scan_used_monthly = scan_used_monthly + 1
  FROM qr_codes qc
  WHERE qc.id = NEW.qr_code_id
    AND ul.user_id = qc.user_id;

  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION increment_scan_count()
  IS 'Met a jour les compteurs de scan (QR + quotas user) a chaque scan enregistre';

CREATE TRIGGER on_scan_recorded
  AFTER INSERT ON qr_scans
  FOR EACH ROW EXECUTE FUNCTION increment_scan_count();

-- -------------------------------------------------------
-- 3e. Audit log — enregistrement automatique des operations sensibles
-- -------------------------------------------------------
-- Fonction generique : capture l'ancien et le nouveau state en JSONB.
-- Attachee aux tables critiques (qr_codes, subscriptions, organizations).

CREATE OR REPLACE FUNCTION audit_trigger_func()
RETURNS TRIGGER AS $$
DECLARE
  _user_id uuid;
  _action  text;
BEGIN
  -- Tente de recuperer l'utilisateur courant via Supabase auth
  _user_id := auth.uid();

  IF TG_OP = 'DELETE' THEN
    _action := 'DELETE';
    INSERT INTO audit_log (user_id, action, table_name, record_id, old_data)
    VALUES (_user_id, _action, TG_TABLE_NAME, OLD.id, to_jsonb(OLD));
    RETURN OLD;
  ELSIF TG_OP = 'UPDATE' THEN
    _action := 'UPDATE';
    INSERT INTO audit_log (user_id, action, table_name, record_id, old_data, new_data)
    VALUES (_user_id, _action, TG_TABLE_NAME, NEW.id, to_jsonb(OLD), to_jsonb(NEW));
    RETURN NEW;
  ELSIF TG_OP = 'INSERT' THEN
    _action := 'INSERT';
    INSERT INTO audit_log (user_id, action, table_name, record_id, new_data)
    VALUES (_user_id, _action, TG_TABLE_NAME, NEW.id, to_jsonb(NEW));
    RETURN NEW;
  END IF;
  RETURN NULL;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION audit_trigger_func()
  IS 'Enregistre les changements dans audit_log pour tracabilite';

-- Attachement aux tables sensibles
CREATE TRIGGER trg_audit_qr_codes
  AFTER INSERT OR UPDATE OR DELETE ON qr_codes
  FOR EACH ROW EXECUTE FUNCTION audit_trigger_func();

CREATE TRIGGER trg_audit_subscriptions
  AFTER INSERT OR UPDATE OR DELETE ON subscriptions
  FOR EACH ROW EXECUTE FUNCTION audit_trigger_func();

CREATE TRIGGER trg_audit_organizations
  AFTER INSERT OR UPDATE OR DELETE ON organizations
  FOR EACH ROW EXECUTE FUNCTION audit_trigger_func();

CREATE TRIGGER trg_audit_api_keys
  AFTER INSERT OR UPDATE OR DELETE ON api_keys
  FOR EACH ROW EXECUTE FUNCTION audit_trigger_func();
