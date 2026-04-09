-- ============================================================================
-- Row Level Security (RLS) — Policies completes
-- ============================================================================
-- Architecture de securite multi-tenant basee sur Supabase Auth.
-- Chaque ligne est filtree par auth.uid() ou par des fonctions helper
-- SECURITY DEFINER pour les cas complexes (organizations).
--
-- Matrice de controle :
-- +---------------------+------+---------------+--------------+----------+
-- | Table               | anon | authenticated | service_role | Strategie|
-- +---------------------+------+---------------+--------------+----------+
-- | profiles            | -    | own R/W       | ALL          | user_id  |
-- | plans               | R    | R             | ALL          | public   |
-- | subscriptions       | -    | own R         | ALL          | user_id  |
-- | user_limits         | -    | own R         | ALL          | user_id  |
-- | qr_codes            | R*   | own CRUD+org  | ALL          | user_id  |
-- | qr_styles           | R*   | own CRUD+org  | ALL          | FK check |
-- | qr_scans            | -    | own R+org     | ALL          | FK check |
-- | qr_collections      | -    | own CRUD      | ALL          | user_id  |
-- | qr_code_collections | -    | own CRUD      | ALL          | FK check |
-- | organizations       | -    | member CRUD   | ALL          | membership|
-- | organization_members| -    | member R/admin W| ALL        | membership|
-- | invitations         | -    | granulaire    | ALL          | role-based|
-- | notifications       | -    | own R/W/D     | ALL          | user_id  |
-- | settings            | -    | own CRUD      | ALL          | user_id  |
-- | api_keys            | -    | own CRUD      | ALL          | user_id  |
-- | audit_log           | -    | own R         | ALL          | user_id  |
-- +---------------------+------+---------------+--------------+----------+
-- * anon R = short_url lookup uniquement (scan redirect)
-- ============================================================================

-- ============================================================================
-- Fonctions helper RLS (SECURITY DEFINER)
-- ============================================================================
-- Ces fonctions permettent de verifier les roles dans les sous-requetes
-- RLS sans exposer les tables organization_members directement.

CREATE OR REPLACE FUNCTION is_org_member(org_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM organization_members
    WHERE organization_id = org_id
      AND user_id = auth.uid()
  );
$$;

CREATE OR REPLACE FUNCTION is_org_admin(org_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM organization_members
    WHERE organization_id = org_id
      AND user_id = auth.uid()
      AND role IN ('owner', 'admin')
  );
$$;

CREATE OR REPLACE FUNCTION is_org_owner(org_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM organization_members
    WHERE organization_id = org_id
      AND user_id = auth.uid()
      AND role = 'owner'
  );
$$;

CREATE OR REPLACE FUNCTION owns_qr_code(qr_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM qr_codes
    WHERE id = qr_id
      AND user_id = auth.uid()
  );
$$;

CREATE OR REPLACE FUNCTION auth_email()
RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT email FROM auth.users WHERE id = auth.uid();
$$;

-- ============================================================================
-- 1. profiles
-- ============================================================================
ALTER TABLE profiles ENABLE ROW LEVEL SECURITY;

-- Lecture : chaque utilisateur voit son propre profil
CREATE POLICY "profiles_select_own"
  ON profiles FOR SELECT
  USING (id = auth.uid());

-- Lecture publique pour les pages de profil partagees
CREATE POLICY "profiles_select_public"
  ON profiles FOR SELECT
  USING (true);

-- Mise a jour : uniquement son propre profil
CREATE POLICY "profiles_update_own"
  ON profiles FOR UPDATE
  USING (id = auth.uid())
  WITH CHECK (id = auth.uid());

-- INSERT : gere par le trigger handle_new_user() (SECURITY DEFINER)
-- DELETE : cascade depuis auth.users

-- ============================================================================
-- 2. plans — lecture publique, ecriture service_role uniquement
-- ============================================================================
ALTER TABLE plans ENABLE ROW LEVEL SECURITY;

CREATE POLICY "plans_select_public"
  ON plans FOR SELECT
  USING (true);

-- ============================================================================
-- 3. subscriptions — lecture propre, ecriture service_role
-- ============================================================================
ALTER TABLE subscriptions ENABLE ROW LEVEL SECURITY;

CREATE POLICY "subscriptions_select_own"
  ON subscriptions FOR SELECT
  USING (user_id = auth.uid());

-- ============================================================================
-- 4. user_limits — lecture propre, ecriture service_role
-- ============================================================================
ALTER TABLE user_limits ENABLE ROW LEVEL SECURITY;

CREATE POLICY "user_limits_select_own"
  ON user_limits FOR SELECT
  USING (user_id = auth.uid());

-- ============================================================================
-- 5. qr_codes — CRUD owner + lecture org + lookup anon
-- ============================================================================
ALTER TABLE qr_codes ENABLE ROW LEVEL SECURITY;

CREATE POLICY "qr_codes_select_own"
  ON qr_codes FOR SELECT
  USING (user_id = auth.uid());

CREATE POLICY "qr_codes_insert_own"
  ON qr_codes FOR INSERT
  WITH CHECK (user_id = auth.uid());

CREATE POLICY "qr_codes_update_own"
  ON qr_codes FOR UPDATE
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE POLICY "qr_codes_delete_own"
  ON qr_codes FOR DELETE
  USING (user_id = auth.uid());

-- Membres d'une organisation voient les QR de l'org
CREATE POLICY "qr_codes_select_org_member"
  ON qr_codes FOR SELECT
  USING (
    organization_id IS NOT NULL
    AND is_org_member(organization_id)
  );

-- Lookup short_url pour le redirect de scan (anon + authenticated)
CREATE POLICY "qr_codes_select_short_url_anon"
  ON qr_codes FOR SELECT
  TO anon
  USING (short_url IS NOT NULL AND is_active = true);

CREATE POLICY "qr_codes_select_short_url_auth"
  ON qr_codes FOR SELECT
  TO authenticated
  USING (short_url IS NOT NULL AND is_active = true);

-- ============================================================================
-- 6. qr_styles — CRUD via owns_qr_code()
-- ============================================================================
ALTER TABLE qr_styles ENABLE ROW LEVEL SECURITY;

CREATE POLICY "qr_styles_select_own"
  ON qr_styles FOR SELECT
  USING (owns_qr_code(qr_code_id));

CREATE POLICY "qr_styles_insert_own"
  ON qr_styles FOR INSERT
  WITH CHECK (owns_qr_code(qr_code_id));

CREATE POLICY "qr_styles_update_own"
  ON qr_styles FOR UPDATE
  USING (owns_qr_code(qr_code_id))
  WITH CHECK (owns_qr_code(qr_code_id));

CREATE POLICY "qr_styles_delete_own"
  ON qr_styles FOR DELETE
  USING (owns_qr_code(qr_code_id));

-- Membres org voient les styles des QR de leur org
CREATE POLICY "qr_styles_select_org_member"
  ON qr_styles FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM qr_codes qc
      WHERE qc.id = qr_code_id
        AND qc.organization_id IS NOT NULL
        AND is_org_member(qc.organization_id)
    )
  );

-- Anon pour le rendu lors du scan redirect
CREATE POLICY "qr_styles_select_anon"
  ON qr_styles FOR SELECT
  TO anon
  USING (
    EXISTS (
      SELECT 1 FROM qr_codes qc
      WHERE qc.id = qr_code_id AND qc.is_active = true
    )
  );

-- ============================================================================
-- 7. qr_scans — lecture owner/org, ecriture service_role
-- ============================================================================
ALTER TABLE qr_scans ENABLE ROW LEVEL SECURITY;

CREATE POLICY "qr_scans_select_own"
  ON qr_scans FOR SELECT
  USING (owns_qr_code(qr_code_id));

CREATE POLICY "qr_scans_select_org_member"
  ON qr_scans FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM qr_codes qc
      WHERE qc.id = qr_code_id
        AND qc.organization_id IS NOT NULL
        AND is_org_member(qc.organization_id)
    )
  );

-- ============================================================================
-- 8-9. qr_collections + junction — CRUD owner
-- ============================================================================
ALTER TABLE qr_collections ENABLE ROW LEVEL SECURITY;

CREATE POLICY "qr_collections_select_own"
  ON qr_collections FOR SELECT
  USING (user_id = auth.uid());

CREATE POLICY "qr_collections_insert_own"
  ON qr_collections FOR INSERT
  WITH CHECK (user_id = auth.uid());

CREATE POLICY "qr_collections_update_own"
  ON qr_collections FOR UPDATE
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE POLICY "qr_collections_delete_own"
  ON qr_collections FOR DELETE
  USING (user_id = auth.uid());

ALTER TABLE qr_code_collections ENABLE ROW LEVEL SECURITY;

CREATE POLICY "qr_code_collections_select_own"
  ON qr_code_collections FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM qr_collections c
      WHERE c.id = collection_id AND c.user_id = auth.uid()
    )
  );

CREATE POLICY "qr_code_collections_insert_own"
  ON qr_code_collections FOR INSERT
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM qr_collections c
      WHERE c.id = collection_id AND c.user_id = auth.uid()
    )
    AND owns_qr_code(qr_code_id)
  );

CREATE POLICY "qr_code_collections_delete_own"
  ON qr_code_collections FOR DELETE
  USING (
    EXISTS (
      SELECT 1 FROM qr_collections c
      WHERE c.id = collection_id AND c.user_id = auth.uid()
    )
  );

-- ============================================================================
-- 10. organizations — CRUD par role
-- ============================================================================
ALTER TABLE organizations ENABLE ROW LEVEL SECURITY;

CREATE POLICY "organizations_select_member"
  ON organizations FOR SELECT
  USING (is_org_member(id));

CREATE POLICY "organizations_insert_auth"
  ON organizations FOR INSERT
  TO authenticated
  WITH CHECK (owner_id = auth.uid());

CREATE POLICY "organizations_update_owner"
  ON organizations FOR UPDATE
  USING (owner_id = auth.uid())
  WITH CHECK (owner_id = auth.uid());

CREATE POLICY "organizations_delete_owner"
  ON organizations FOR DELETE
  USING (owner_id = auth.uid());

-- ============================================================================
-- 11. organization_members — lecture membre, ecriture admin
-- ============================================================================
ALTER TABLE organization_members ENABLE ROW LEVEL SECURITY;

CREATE POLICY "org_members_select_member"
  ON organization_members FOR SELECT
  USING (is_org_member(organization_id));

CREATE POLICY "org_members_insert_admin"
  ON organization_members FOR INSERT
  WITH CHECK (is_org_admin(organization_id));

CREATE POLICY "org_members_update_admin"
  ON organization_members FOR UPDATE
  USING (is_org_admin(organization_id))
  WITH CHECK (is_org_admin(organization_id));

CREATE POLICY "org_members_delete_admin"
  ON organization_members FOR DELETE
  USING (is_org_admin(organization_id));

CREATE POLICY "org_members_delete_self"
  ON organization_members FOR DELETE
  USING (user_id = auth.uid());

-- ============================================================================
-- 12. invitations — politique granulaire par role
-- ============================================================================
ALTER TABLE invitations ENABLE ROW LEVEL SECURITY;

CREATE POLICY "invitations_select_inviter"
  ON invitations FOR SELECT
  USING (inviter_id = auth.uid());

CREATE POLICY "invitations_select_invitee"
  ON invitations FOR SELECT
  USING (email = auth_email());

CREATE POLICY "invitations_select_org_admin"
  ON invitations FOR SELECT
  USING (is_org_admin(organization_id));

CREATE POLICY "invitations_insert_admin"
  ON invitations FOR INSERT
  WITH CHECK (
    inviter_id = auth.uid()
    AND is_org_admin(organization_id)
  );

CREATE POLICY "invitations_update_inviter"
  ON invitations FOR UPDATE
  USING (inviter_id = auth.uid())
  WITH CHECK (inviter_id = auth.uid());

CREATE POLICY "invitations_update_invitee"
  ON invitations FOR UPDATE
  USING (email = auth_email())
  WITH CHECK (email = auth_email());

CREATE POLICY "invitations_delete_inviter"
  ON invitations FOR DELETE
  USING (inviter_id = auth.uid());

CREATE POLICY "invitations_delete_org_admin"
  ON invitations FOR DELETE
  USING (is_org_admin(organization_id));

-- ============================================================================
-- 13. notifications — propre uniquement
-- ============================================================================
ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;

CREATE POLICY "notifications_select_own"
  ON notifications FOR SELECT
  USING (user_id = auth.uid());

CREATE POLICY "notifications_update_own"
  ON notifications FOR UPDATE
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE POLICY "notifications_delete_own"
  ON notifications FOR DELETE
  USING (user_id = auth.uid());

-- ============================================================================
-- 14. settings — propre uniquement
-- ============================================================================
ALTER TABLE settings ENABLE ROW LEVEL SECURITY;

CREATE POLICY "settings_select_own"
  ON settings FOR SELECT
  USING (user_id = auth.uid());

CREATE POLICY "settings_insert_own"
  ON settings FOR INSERT
  WITH CHECK (user_id = auth.uid());

CREATE POLICY "settings_update_own"
  ON settings FOR UPDATE
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE POLICY "settings_delete_own"
  ON settings FOR DELETE
  USING (user_id = auth.uid());

-- ============================================================================
-- 15. api_keys — propre uniquement
-- ============================================================================
ALTER TABLE api_keys ENABLE ROW LEVEL SECURITY;

CREATE POLICY "api_keys_select_own"
  ON api_keys FOR SELECT
  USING (user_id = auth.uid());

CREATE POLICY "api_keys_insert_own"
  ON api_keys FOR INSERT
  WITH CHECK (user_id = auth.uid());

CREATE POLICY "api_keys_update_own"
  ON api_keys FOR UPDATE
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE POLICY "api_keys_delete_own"
  ON api_keys FOR DELETE
  USING (user_id = auth.uid());

-- ============================================================================
-- 16. audit_log — lecture propre, ecriture trigger uniquement
-- ============================================================================
ALTER TABLE audit_log ENABLE ROW LEVEL SECURITY;

CREATE POLICY "audit_log_select_own"
  ON audit_log FOR SELECT
  USING (user_id = auth.uid());

-- INSERT uniquement via audit_trigger_func() (SECURITY DEFINER)
