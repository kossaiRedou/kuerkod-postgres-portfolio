-- ============================================================================
-- Migration V002 — Row Level Security policies
-- ============================================================================
-- Date    : 2025-12-05
-- Auteur  : Aibykalmaya
-- Depends : V001_initial_schema.sql
-- Action  : Active RLS sur toutes les tables + cree les policies
-- Rollback: Disable RLS + DROP toutes les policies
-- ============================================================================

BEGIN;

-- Helper functions (SECURITY DEFINER)
CREATE OR REPLACE FUNCTION is_org_member(org_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM organization_members WHERE organization_id = org_id AND user_id = auth.uid());
$$;

CREATE OR REPLACE FUNCTION is_org_admin(org_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM organization_members WHERE organization_id = org_id AND user_id = auth.uid() AND role IN ('owner', 'admin'));
$$;

CREATE OR REPLACE FUNCTION owns_qr_code(qr_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM qr_codes WHERE id = qr_id AND user_id = auth.uid());
$$;

CREATE OR REPLACE FUNCTION auth_email() RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT email FROM auth.users WHERE id = auth.uid();
$$;

-- Enable RLS on all tables
ALTER TABLE profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE user_limits ENABLE ROW LEVEL SECURITY;
ALTER TABLE qr_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE qr_styles ENABLE ROW LEVEL SECURITY;
ALTER TABLE qr_scans ENABLE ROW LEVEL SECURITY;
ALTER TABLE qr_collections ENABLE ROW LEVEL SECURITY;
ALTER TABLE qr_code_collections ENABLE ROW LEVEL SECURITY;
ALTER TABLE organizations ENABLE ROW LEVEL SECURITY;
ALTER TABLE organization_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE invitations ENABLE ROW LEVEL SECURITY;
ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE api_keys ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_log ENABLE ROW LEVEL SECURITY;

-- Policies (voir security/rls_policies.sql pour le detail commente)
-- Ici version condensee pour la migration

-- profiles
CREATE POLICY "profiles_select_own" ON profiles FOR SELECT USING (id = auth.uid());
CREATE POLICY "profiles_update_own" ON profiles FOR UPDATE USING (id = auth.uid()) WITH CHECK (id = auth.uid());

-- plans (public read)
CREATE POLICY "plans_select_public" ON plans FOR SELECT USING (true);

-- subscriptions
CREATE POLICY "subscriptions_select_own" ON subscriptions FOR SELECT USING (user_id = auth.uid());

-- user_limits
CREATE POLICY "user_limits_select_own" ON user_limits FOR SELECT USING (user_id = auth.uid());

-- qr_codes (owner CRUD + org read + anon short_url lookup)
CREATE POLICY "qr_codes_select_own" ON qr_codes FOR SELECT USING (user_id = auth.uid());
CREATE POLICY "qr_codes_insert_own" ON qr_codes FOR INSERT WITH CHECK (user_id = auth.uid());
CREATE POLICY "qr_codes_update_own" ON qr_codes FOR UPDATE USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
CREATE POLICY "qr_codes_delete_own" ON qr_codes FOR DELETE USING (user_id = auth.uid());
CREATE POLICY "qr_codes_select_org" ON qr_codes FOR SELECT USING (organization_id IS NOT NULL AND is_org_member(organization_id));
CREATE POLICY "qr_codes_select_anon" ON qr_codes FOR SELECT TO anon USING (short_url IS NOT NULL AND is_active = true);

-- qr_styles
CREATE POLICY "qr_styles_select_own" ON qr_styles FOR SELECT USING (owns_qr_code(qr_code_id));
CREATE POLICY "qr_styles_insert_own" ON qr_styles FOR INSERT WITH CHECK (owns_qr_code(qr_code_id));
CREATE POLICY "qr_styles_update_own" ON qr_styles FOR UPDATE USING (owns_qr_code(qr_code_id)) WITH CHECK (owns_qr_code(qr_code_id));
CREATE POLICY "qr_styles_delete_own" ON qr_styles FOR DELETE USING (owns_qr_code(qr_code_id));

-- qr_scans
CREATE POLICY "qr_scans_select_own" ON qr_scans FOR SELECT USING (owns_qr_code(qr_code_id));

-- collections
CREATE POLICY "collections_select_own" ON qr_collections FOR SELECT USING (user_id = auth.uid());
CREATE POLICY "collections_insert_own" ON qr_collections FOR INSERT WITH CHECK (user_id = auth.uid());
CREATE POLICY "collections_update_own" ON qr_collections FOR UPDATE USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
CREATE POLICY "collections_delete_own" ON qr_collections FOR DELETE USING (user_id = auth.uid());

-- organizations
CREATE POLICY "orgs_select_member" ON organizations FOR SELECT USING (is_org_member(id));
CREATE POLICY "orgs_insert_auth" ON organizations FOR INSERT TO authenticated WITH CHECK (owner_id = auth.uid());
CREATE POLICY "orgs_update_owner" ON organizations FOR UPDATE USING (owner_id = auth.uid()) WITH CHECK (owner_id = auth.uid());
CREATE POLICY "orgs_delete_owner" ON organizations FOR DELETE USING (owner_id = auth.uid());

-- notifications
CREATE POLICY "notifs_select_own" ON notifications FOR SELECT USING (user_id = auth.uid());
CREATE POLICY "notifs_update_own" ON notifications FOR UPDATE USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
CREATE POLICY "notifs_delete_own" ON notifications FOR DELETE USING (user_id = auth.uid());

-- settings
CREATE POLICY "settings_select_own" ON settings FOR SELECT USING (user_id = auth.uid());
CREATE POLICY "settings_insert_own" ON settings FOR INSERT WITH CHECK (user_id = auth.uid());
CREATE POLICY "settings_update_own" ON settings FOR UPDATE USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
CREATE POLICY "settings_delete_own" ON settings FOR DELETE USING (user_id = auth.uid());

-- api_keys
CREATE POLICY "api_keys_select_own" ON api_keys FOR SELECT USING (user_id = auth.uid());
CREATE POLICY "api_keys_insert_own" ON api_keys FOR INSERT WITH CHECK (user_id = auth.uid());
CREATE POLICY "api_keys_update_own" ON api_keys FOR UPDATE USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
CREATE POLICY "api_keys_delete_own" ON api_keys FOR DELETE USING (user_id = auth.uid());

-- audit_log
CREATE POLICY "audit_select_own" ON audit_log FOR SELECT USING (user_id = auth.uid());

COMMIT;
