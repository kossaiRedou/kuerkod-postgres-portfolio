-- ============================================================================
-- Strategie d'indexation — justification par cas d'usage
-- ============================================================================
-- Chaque index est justifie par un pattern de requete reel.
-- On evite les index sur les colonnes deja indexees par PRIMARY KEY ou UNIQUE.
-- Convention : idx_<table>_<colonnes>
-- ============================================================================

-- -------------------------------------------------------
-- profiles
-- -------------------------------------------------------
-- Lookup rapide par fournisseur OAuth pour eviter les doublons a l'inscription.
CREATE INDEX idx_profiles_google_id
  ON profiles(google_id)
  WHERE google_id IS NOT NULL;

CREATE INDEX idx_profiles_facebook_id
  ON profiles(facebook_id)
  WHERE facebook_id IS NOT NULL;

-- Recherche de l'abonne Stripe lors du traitement des webhooks.
CREATE INDEX idx_profiles_stripe_cid
  ON profiles(stripe_customer_id)
  WHERE stripe_customer_id IS NOT NULL;

-- Filtrage dashboard admin par tier (WHERE user_type = 'pro').
CREATE INDEX idx_profiles_user_type
  ON profiles(user_type);

-- -------------------------------------------------------
-- subscriptions
-- -------------------------------------------------------
-- Page billing : chercher l'abonnement actif d'un user.
CREATE INDEX idx_subscriptions_user_id
  ON subscriptions(user_id);

-- Dashboard admin : filtrer par statut (active, past_due...).
CREATE INDEX idx_subscriptions_status
  ON subscriptions(status);

-- Webhook Stripe : lookup par stripe_subscription_id.
CREATE INDEX idx_subscriptions_stripe_sid
  ON subscriptions(stripe_subscription_id)
  WHERE stripe_subscription_id IS NOT NULL;

-- -------------------------------------------------------
-- qr_codes
-- -------------------------------------------------------
-- Liste "mes QR codes" triee par date (page principale du dashboard).
CREATE INDEX idx_qr_codes_user_created
  ON qr_codes(user_id, created_at DESC);

-- Filtrage par organisation (equipe).
CREATE INDEX idx_qr_codes_org_id
  ON qr_codes(organization_id)
  WHERE organization_id IS NOT NULL;

-- Filtre par type de contenu (url, vcard, wifi...).
CREATE INDEX idx_qr_codes_content_type
  ON qr_codes(content_type);

-- Listing des QR dynamiques pour la page de gestion.
CREATE INDEX idx_qr_codes_is_dynamic
  ON qr_codes(is_dynamic)
  WHERE is_dynamic = true;

-- Recherche full-text sur le titre (pg_trgm).
CREATE INDEX idx_qr_codes_title_trgm
  ON qr_codes USING gin (title gin_trgm_ops);

-- -------------------------------------------------------
-- qr_scans (table haute volumetrie — indexation critique)
-- -------------------------------------------------------
-- Graphique temporel des scans par QR code (requete la plus frequente).
CREATE INDEX idx_qr_scans_qr_scanned
  ON qr_scans(qr_code_id, scanned_at DESC);

-- Dashboard global : scans par jour/semaine/mois tous QR confondus.
CREATE INDEX idx_qr_scans_scanned_at
  ON qr_scans(scanned_at DESC);

-- Analytics : top pays.
CREATE INDEX idx_qr_scans_country
  ON qr_scans(country)
  WHERE country IS NOT NULL;

-- Analytics : repartition par device.
CREATE INDEX idx_qr_scans_device_type
  ON qr_scans(device_type)
  WHERE device_type IS NOT NULL;

-- Detection des scans uniques dans les 24h (deduplication).
CREATE INDEX idx_qr_scans_ip_dedup
  ON qr_scans(qr_code_id, ip_hash, scanned_at DESC)
  WHERE ip_hash IS NOT NULL;

-- -------------------------------------------------------
-- qr_collections & qr_code_collections
-- -------------------------------------------------------
CREATE INDEX idx_qr_collections_user_id
  ON qr_collections(user_id);

-- Reverse lookup : "dans quelles collections est ce QR ?"
CREATE INDEX idx_qr_code_collections_qr
  ON qr_code_collections(qr_code_id);

-- -------------------------------------------------------
-- organizations & members
-- -------------------------------------------------------
CREATE INDEX idx_organizations_owner_id
  ON organizations(owner_id);

CREATE INDEX idx_organizations_status
  ON organizations(status);

CREATE INDEX idx_org_members_user_id
  ON organization_members(user_id);

-- Lookup RBAC : "quels admins dans cette org ?"
CREATE INDEX idx_org_members_role
  ON organization_members(organization_id, role);

-- -------------------------------------------------------
-- invitations
-- -------------------------------------------------------
CREATE INDEX idx_invitations_org_id
  ON invitations(organization_id);

-- Login : "ai-je des invitations en attente ?"
CREATE INDEX idx_invitations_email
  ON invitations(email);

-- Cron cleanup : trouver les invitations expirees.
CREATE INDEX idx_invitations_expires
  ON invitations(expires_at)
  WHERE status = 'pending';

-- -------------------------------------------------------
-- notifications
-- -------------------------------------------------------
CREATE INDEX idx_notifications_user_id
  ON notifications(user_id);

-- Badge "non lues" dans le header (index partiel pour la perf).
CREATE INDEX idx_notifications_user_unread
  ON notifications(user_id)
  WHERE is_read = false;

-- Pagination chronologique.
CREATE INDEX idx_notifications_created
  ON notifications(created_at DESC);

-- -------------------------------------------------------
-- api_keys
-- -------------------------------------------------------
CREATE INDEX idx_api_keys_user_id
  ON api_keys(user_id);

-- Authentification API : lookup par prefix pour identifier la cle.
CREATE INDEX idx_api_keys_prefix
  ON api_keys(prefix);

-- Filtrer les cles actives uniquement.
CREATE INDEX idx_api_keys_active
  ON api_keys(user_id, status)
  WHERE status = 'active';

-- -------------------------------------------------------
-- audit_log
-- -------------------------------------------------------
-- Consultation par utilisateur.
CREATE INDEX idx_audit_log_user_id
  ON audit_log(user_id)
  WHERE user_id IS NOT NULL;

-- Recherche par table et action (admin console).
CREATE INDEX idx_audit_log_table_action
  ON audit_log(table_name, action);

-- Pagination chronologique.
CREATE INDEX idx_audit_log_created
  ON audit_log(created_at DESC);
