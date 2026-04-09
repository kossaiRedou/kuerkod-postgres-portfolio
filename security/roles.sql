-- ============================================================================
-- Roles et privileges PostgreSQL — Architecture Supabase
-- ============================================================================
-- Supabase fournit des roles preconfigures. Ce fichier documente leur usage
-- dans Kuerkod et definit les grants explicites pour chaque table.
--
-- Roles Supabase :
--   anon            : requetes non authentifiees (visiteurs)
--   authenticated   : utilisateurs connectes (JWT valide)
--   service_role    : backend de confiance (bypass RLS)
--   supabase_admin  : administration (migrations, DDL)
-- ============================================================================

-- ============================================================================
-- 1. REVOKE par defaut — principe du moindre privilege
-- ============================================================================
-- On revoque tout acces public, puis on accorde table par table.

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon, authenticated;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public FROM anon, authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon, authenticated;

-- ============================================================================
-- 2. GRANTS pour le role `anon` (visiteurs non connectes)
-- ============================================================================
-- Acces tres restreint : lecture plans (page pricing) et lookup short_url.

GRANT SELECT ON plans TO anon;
GRANT SELECT ON qr_codes TO anon;       -- RLS limite a short_url + is_active
GRANT SELECT ON qr_styles TO anon;      -- Pour le rendu lors du scan redirect

-- ============================================================================
-- 3. GRANTS pour le role `authenticated` (utilisateurs connectes)
-- ============================================================================

-- profiles : lecture + mise a jour de son propre profil
GRANT SELECT, UPDATE ON profiles TO authenticated;

-- plans : lecture seule (page pricing)
GRANT SELECT ON plans TO authenticated;

-- subscriptions : lecture de son propre abonnement
GRANT SELECT ON subscriptions TO authenticated;

-- user_limits : lecture de ses propres quotas
GRANT SELECT ON user_limits TO authenticated;

-- qr_codes : CRUD complet (RLS filtre par user_id)
GRANT SELECT, INSERT, UPDATE, DELETE ON qr_codes TO authenticated;

-- qr_styles : CRUD complet (RLS via owns_qr_code())
GRANT SELECT, INSERT, UPDATE, DELETE ON qr_styles TO authenticated;

-- qr_scans : lecture seule (les inserts sont faits par service_role)
GRANT SELECT ON qr_scans TO authenticated;

-- qr_collections + junction : CRUD complet
GRANT SELECT, INSERT, UPDATE, DELETE ON qr_collections TO authenticated;
GRANT SELECT, INSERT, DELETE ON qr_code_collections TO authenticated;

-- organizations : CRUD (RLS filtre par membership)
GRANT SELECT, INSERT, UPDATE, DELETE ON organizations TO authenticated;

-- organization_members : lecture + gestion (RLS via is_org_admin)
GRANT SELECT, INSERT, UPDATE, DELETE ON organization_members TO authenticated;

-- invitations : CRUD (RLS granulaire inviter/invitee/admin)
GRANT SELECT, INSERT, UPDATE, DELETE ON invitations TO authenticated;

-- notifications : lecture + mise a jour (mark read) + suppression
GRANT SELECT, UPDATE, DELETE ON notifications TO authenticated;

-- settings : CRUD cle-valeur
GRANT SELECT, INSERT, UPDATE, DELETE ON settings TO authenticated;

-- api_keys : CRUD
GRANT SELECT, INSERT, UPDATE, DELETE ON api_keys TO authenticated;

-- audit_log : lecture seule (pour la page historique)
GRANT SELECT ON audit_log TO authenticated;

-- Sequences necessaires pour les inserts (plans.id est serial)
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO authenticated;

-- ============================================================================
-- 4. GRANTS pour le role `service_role` (backend de confiance)
-- ============================================================================
-- Le service_role bypass RLS nativement. On lui accorde ALL pour les
-- operations serverside : webhooks Stripe, tracking scans, cron jobs.

GRANT ALL ON ALL TABLES IN SCHEMA public TO service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO service_role;
GRANT ALL ON ALL FUNCTIONS IN SCHEMA public TO service_role;

-- ============================================================================
-- 5. Fonctions SECURITY DEFINER — elevation de privileges controlees
-- ============================================================================
-- Ces fonctions s'executent avec les droits de leur createur (superuser),
-- permettant au role authenticated d'effectuer des operations croisees
-- (ex: verifier le membership d'un autre user dans une org).
--
-- Liste des fonctions SECURITY DEFINER :
--   is_org_member(org_id)     — verifie si auth.uid() est membre
--   is_org_admin(org_id)      — verifie si auth.uid() est admin/owner
--   is_org_owner(org_id)      — verifie si auth.uid() est owner
--   owns_qr_code(qr_id)      — verifie si auth.uid() possede le QR
--   auth_email()              — retourne l'email de l'utilisateur courant
--   handle_new_user()         — creation profil (trigger auth.users)
--   handle_new_profile()      — initialisation limites (trigger profiles)
--   increment_scan_count()    — mise a jour compteurs (trigger qr_scans)
--   audit_trigger_func()      — enregistrement audit (trigger multi-tables)
--
-- Toutes ces fonctions ont SET search_path = public pour prevenir
-- les attaques par manipulation du search_path.
