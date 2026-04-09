-- ============================================================================
-- Schema principal — 15 tables
-- ============================================================================
-- Architecture multi-tenant SaaS avec isolation par Row Level Security.
-- Chaque table porte des commentaires COMMENT ON pour l'auto-documentation.
-- Les UUID sont generes cote serveur via gen_random_uuid() (pgcrypto).
-- ============================================================================

-- -------------------------------------------------------
-- 1. profiles — extension du systeme d'authentification
-- -------------------------------------------------------
-- Stocke les informations publiques de l'utilisateur.
-- La cle primaire est l'UUID du systeme auth (pas d'auto-increment).
-- Un trigger cree automatiquement le profil a l'inscription.

CREATE TABLE profiles (
  id                 uuid        PRIMARY KEY,  -- FK vers auth.users(id)
  name               text,
  avatar_url         text,
  user_type          text        NOT NULL DEFAULT 'free',
  stripe_customer_id text,
  phone              text,
  company            text,
  auth_type          text        NOT NULL DEFAULT 'email',
  google_id          text,
  facebook_id        text,
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE  profiles                    IS 'Profil utilisateur public, extension de auth.users';
COMMENT ON COLUMN profiles.user_type          IS 'Tier actuel: free, starter, pro, enterprise';
COMMENT ON COLUMN profiles.stripe_customer_id IS 'ID client Stripe pour la facturation';
COMMENT ON COLUMN profiles.auth_type          IS 'Methode d''inscription: email, google, facebook';

-- -------------------------------------------------------
-- 2. plans — grille tarifaire
-- -------------------------------------------------------
-- Table de reference immuable (seed data). Les limites de chaque plan
-- sont stockees en JSONB pour permettre l'ajout de nouvelles features
-- sans migration de schema.

CREATE TABLE plans (
  id                      serial      PRIMARY KEY,
  name                    text        NOT NULL UNIQUE,
  display_name            text        NOT NULL,
  price_monthly           decimal(10,2) NOT NULL DEFAULT 0,
  price_yearly            decimal(10,2) NOT NULL DEFAULT 0,
  stripe_price_id_monthly text,
  stripe_price_id_yearly  text,
  features                jsonb       NOT NULL DEFAULT '{}',
  limits                  jsonb       NOT NULL DEFAULT '{}',
  is_active               boolean     NOT NULL DEFAULT true,
  sort_order              int         NOT NULL DEFAULT 0,
  created_at              timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE  plans           IS 'Grille tarifaire SaaS (Free, Starter, Pro, Enterprise)';
COMMENT ON COLUMN plans.features  IS 'Features activees par plan (JSONB flexible)';
COMMENT ON COLUMN plans.limits    IS 'Quotas numeriques par plan: {"qr_codes": 50, "scans_monthly": 5000, ...}';

-- -------------------------------------------------------
-- 3. subscriptions — abonnements Stripe
-- -------------------------------------------------------
-- Lie un utilisateur a un plan. Le webhook Stripe maintient cette
-- table synchronisee avec le statut reel du paiement.

CREATE TABLE subscriptions (
  id                      uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id                 uuid        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  plan_id                 int         NOT NULL REFERENCES plans(id) ON DELETE RESTRICT,
  stripe_subscription_id  text,
  stripe_customer_id      text,
  status                  text        NOT NULL DEFAULT 'active',
  current_period_start    timestamptz,
  current_period_end      timestamptz,
  cancel_at_period_end    boolean     NOT NULL DEFAULT false,
  created_at              timestamptz NOT NULL DEFAULT now(),
  updated_at              timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE  subscriptions                    IS 'Abonnements utilisateurs synchronises avec Stripe';
COMMENT ON COLUMN subscriptions.status             IS 'active | trialing | past_due | canceled | unpaid';
COMMENT ON COLUMN subscriptions.cancel_at_period_end IS 'true = annulation programmee en fin de periode';

-- -------------------------------------------------------
-- 4. user_limits — quotas et compteurs d'usage
-- -------------------------------------------------------
-- Relation 1:1 avec profiles. Les compteurs (qr_code_used, scan_used_monthly)
-- sont incrementes par les operations applicatives et reinitialises
-- mensuellement par un job cron. La limite -1 signifie illimite.

CREATE TABLE user_limits (
  id                    uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id               uuid        NOT NULL UNIQUE REFERENCES profiles(id) ON DELETE CASCADE,
  qr_code_limit         int         NOT NULL DEFAULT 5,
  qr_code_used          int         NOT NULL DEFAULT 0,
  dynamic_qr_limit      int         NOT NULL DEFAULT 0,
  dynamic_qr_used       int         NOT NULL DEFAULT 0,
  scan_limit_monthly    int         NOT NULL DEFAULT 100,
  scan_used_monthly     int         NOT NULL DEFAULT 0,
  collection_limit      int         NOT NULL DEFAULT 1,
  collection_used       int         NOT NULL DEFAULT 0,
  organization_limit    int         NOT NULL DEFAULT 0,
  member_limit          int         NOT NULL DEFAULT 0,
  bulk_limit            int         NOT NULL DEFAULT 0,
  can_export            boolean     NOT NULL DEFAULT false,
  can_customize_design  boolean     NOT NULL DEFAULT false,
  can_use_api           boolean     NOT NULL DEFAULT false,
  scan_count_reset_date timestamptz,
  created_at            timestamptz NOT NULL DEFAULT now(),
  updated_at            timestamptz NOT NULL DEFAULT now(),

  -- Garde-fou: les compteurs ne peuvent pas etre negatifs
  CONSTRAINT chk_qr_code_used_positive    CHECK (qr_code_used >= 0),
  CONSTRAINT chk_dynamic_qr_used_positive CHECK (dynamic_qr_used >= 0),
  CONSTRAINT chk_scan_used_positive       CHECK (scan_used_monthly >= 0)
);

COMMENT ON TABLE  user_limits                      IS 'Quotas par utilisateur, mis a jour par le lifecycle d''abonnement';
COMMENT ON COLUMN user_limits.scan_count_reset_date IS 'Date du prochain reset mensuel des compteurs de scan';

-- -------------------------------------------------------
-- 5. qr_codes — coeur de la plateforme
-- -------------------------------------------------------
-- Chaque QR code possede un short_url unique utilise pour le tracking.
-- Les QR dynamiques (is_dynamic=true) permettent de modifier le contenu
-- de destination sans changer le QR code imprime.

CREATE TABLE qr_codes (
  id              uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id         uuid        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  organization_id uuid,        -- FK ajoutee apres creation de organizations
  title           text,
  content         text        NOT NULL,
  content_type    text        NOT NULL,
  short_url       text        NOT NULL UNIQUE,
  is_dynamic      boolean     NOT NULL DEFAULT false,
  is_active       boolean     NOT NULL DEFAULT true,
  scan_count      int         NOT NULL DEFAULT 0,
  image_url       text,
  ecc_level       text        NOT NULL DEFAULT 'M',
  metadata        jsonb       DEFAULT '{}',
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),

  CONSTRAINT chk_scan_count_positive CHECK (scan_count >= 0),
  CONSTRAINT chk_ecc_level_valid     CHECK (ecc_level IN ('L', 'M', 'Q', 'H')),
  CONSTRAINT chk_content_type_valid  CHECK (content_type IN (
    'url', 'text', 'email', 'phone', 'sms', 'wifi', 'vcard', 'location'
  ))
);

COMMENT ON TABLE  qr_codes             IS 'QR codes crees par les utilisateurs, statiques ou dynamiques';
COMMENT ON COLUMN qr_codes.short_url   IS 'Identifiant court unique (8 chars) pour le redirect tracking';
COMMENT ON COLUMN qr_codes.is_dynamic  IS 'true = le contenu peut etre modifie apres impression';
COMMENT ON COLUMN qr_codes.metadata    IS 'Donnees extensibles: frame, style presets, tags';

-- -------------------------------------------------------
-- 6. qr_styles — personnalisation visuelle (1:1 avec qr_codes)
-- -------------------------------------------------------

CREATE TABLE qr_styles (
  id                    uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  qr_code_id            uuid        NOT NULL UNIQUE REFERENCES qr_codes(id) ON DELETE CASCADE,
  dot_type              text,
  dot_color             text,
  corner_square_type    text,
  corner_square_color   text,
  corner_dot_type       text,
  corner_dot_color      text,
  background_color      text        NOT NULL DEFAULT '#FFFFFF',
  logo_url              text,
  logo_size             decimal(5,2),
  logo_margin           int,
  width                 int         NOT NULL DEFAULT 300,
  height                int         NOT NULL DEFAULT 300,
  format                text        NOT NULL DEFAULT 'png',
  gradient              jsonb,
  created_at            timestamptz NOT NULL DEFAULT now(),

  CONSTRAINT chk_width_positive   CHECK (width > 0 AND width <= 4096),
  CONSTRAINT chk_height_positive  CHECK (height > 0 AND height <= 4096)
);

COMMENT ON TABLE  qr_styles          IS 'Options de personnalisation visuelle du QR code';
COMMENT ON COLUMN qr_styles.gradient IS 'Configuration de degradge: {"type":"linear","rotation":45,"colorStops":[...]}';

-- -------------------------------------------------------
-- 7. qr_scans — analytics haute volumetrie
-- -------------------------------------------------------
-- Table critique pour la performance. Recoit potentiellement des millions
-- de lignes. Indexee sur (qr_code_id, scanned_at) pour les requetes
-- d'agregation temporelle. Le partitionnement par mois est recommande
-- (voir performance/partitioning.sql).

CREATE TABLE qr_scans (
  id          uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  qr_code_id  uuid        NOT NULL REFERENCES qr_codes(id) ON DELETE CASCADE,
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
  scanned_at  timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE  qr_scans          IS 'Enregistrement de chaque scan avec geolocalisation et device fingerprint';
COMMENT ON COLUMN qr_scans.ip_hash  IS 'SHA-256 tronque de l''IP (RGPD: pas d''IP en clair)';
COMMENT ON COLUMN qr_scans.is_unique IS 'false si meme ip_hash dans les dernieres 24h';

-- -------------------------------------------------------
-- 8. qr_collections — regroupement thematique
-- -------------------------------------------------------

CREATE TABLE qr_collections (
  id          uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  name        text        NOT NULL,
  description text,
  color       text,
  is_default  boolean     NOT NULL DEFAULT false,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE qr_collections IS 'Dossiers de regroupement de QR codes par theme';

-- -------------------------------------------------------
-- 9. qr_code_collections — table de jonction N:N
-- -------------------------------------------------------

CREATE TABLE qr_code_collections (
  id            uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  collection_id uuid        NOT NULL REFERENCES qr_collections(id) ON DELETE CASCADE,
  qr_code_id    uuid        NOT NULL REFERENCES qr_codes(id) ON DELETE CASCADE,
  added_at      timestamptz NOT NULL DEFAULT now(),

  UNIQUE (collection_id, qr_code_id)
);

COMMENT ON TABLE qr_code_collections IS 'Association many-to-many entre QR codes et collections';

-- -------------------------------------------------------
-- 10. organizations — multi-tenancy par equipe
-- -------------------------------------------------------

CREATE TABLE organizations (
  id          uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  name        text        NOT NULL,
  slug        text        UNIQUE,
  owner_id    uuid        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  logo_url    text,
  description text,
  status      text        NOT NULL DEFAULT 'active'
                          CHECK (status IN ('active', 'inactive', 'suspended')),
  settings    jsonb       DEFAULT '{}',
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE  organizations          IS 'Espaces de collaboration multi-utilisateurs';
COMMENT ON COLUMN organizations.slug     IS 'Identifiant URL-safe unique pour l''organisation';
COMMENT ON COLUMN organizations.settings IS 'Parametres flexibles: {"allow_invites": true, "max_members": 10}';

-- FK differee: qr_codes.organization_id -> organizations.id
ALTER TABLE qr_codes
  ADD CONSTRAINT fk_qr_codes_organization
  FOREIGN KEY (organization_id) REFERENCES organizations(id) ON DELETE SET NULL;

-- -------------------------------------------------------
-- 11. organization_members — roles d'equipe
-- -------------------------------------------------------

CREATE TABLE organization_members (
  id              uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid        NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  user_id         uuid        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  role            text        NOT NULL CHECK (role IN ('owner', 'admin', 'member')),
  joined_at       timestamptz NOT NULL DEFAULT now(),

  UNIQUE (organization_id, user_id)
);

COMMENT ON TABLE  organization_members IS 'Membres d''une organisation avec role RBAC';
COMMENT ON COLUMN organization_members.role IS 'owner = proprietaire, admin = gestionnaire, member = collaborateur';

-- -------------------------------------------------------
-- 12. invitations — workflow d'invitation par email
-- -------------------------------------------------------

CREATE TABLE invitations (
  id              uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid        NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  inviter_id      uuid        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  email           text        NOT NULL,
  role            text        NOT NULL DEFAULT 'member',
  token           text        NOT NULL UNIQUE,
  status          text        NOT NULL DEFAULT 'pending'
                              CHECK (status IN ('pending', 'accepted', 'declined', 'expired')),
  expires_at      timestamptz NOT NULL,
  created_at      timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE  invitations            IS 'Invitations par email avec token a usage unique et expiration';
COMMENT ON COLUMN invitations.token      IS 'UUID utilise dans le lien d''invitation (expire apres 7 jours)';
COMMENT ON COLUMN invitations.expires_at IS 'Date d''expiration automatique de l''invitation';

-- -------------------------------------------------------
-- 13. notifications — centre de notifications
-- -------------------------------------------------------

CREATE TABLE notifications (
  id         uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    uuid        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  type       text        NOT NULL,
  title      text        NOT NULL,
  message    text,
  data       jsonb,
  is_read    boolean     NOT NULL DEFAULT false,
  priority   text        NOT NULL DEFAULT 'normal',
  channel    text        NOT NULL DEFAULT 'in_app',
  created_at timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE  notifications      IS 'Notifications in-app et email, generees par les triggers applicatifs';
COMMENT ON COLUMN notifications.data IS 'Payload contextuel: {"qr_id": "...", "scan_count": 1000}';

-- -------------------------------------------------------
-- 14. settings — cle-valeur flexible par utilisateur
-- -------------------------------------------------------

CREATE TABLE settings (
  id         uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    uuid        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  category   text        NOT NULL,
  key        text        NOT NULL,
  value      jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),

  UNIQUE (user_id, category, key)
);

COMMENT ON TABLE settings IS 'Preferences utilisateur sous forme cle-valeur groupees par categorie';

-- -------------------------------------------------------
-- 15. api_keys — acces API programmatique
-- -------------------------------------------------------

CREATE TABLE api_keys (
  id           uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id      uuid        NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  name         text        NOT NULL,
  key_hash     text        NOT NULL,
  prefix       text        NOT NULL,
  permissions  jsonb       DEFAULT '{}',
  status       text        NOT NULL DEFAULT 'active'
                           CHECK (status IN ('active', 'inactive', 'revoked', 'expired')),
  last_used_at timestamptz,
  expires_at   timestamptz,
  created_at   timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE  api_keys          IS 'Cles API hashees (SHA-256) avec prefix visible pour identification';
COMMENT ON COLUMN api_keys.key_hash IS 'Hash SHA-256 de la cle. La cle en clair n''est jamais stockee';
COMMENT ON COLUMN api_keys.prefix   IS 'Les 8 premiers caracteres de la cle (ex: kk_a1b2c3) pour identification';

-- -------------------------------------------------------
-- 16. audit_log — piste d'audit (nouveau)
-- -------------------------------------------------------
-- Enregistre les operations critiques pour la tracabilite.
-- Rempli automatiquement par des triggers sur les tables sensibles.

CREATE TABLE audit_log (
  id           uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id      uuid        REFERENCES profiles(id) ON DELETE SET NULL,
  action       text        NOT NULL,
  table_name   text        NOT NULL,
  record_id    uuid,
  old_data     jsonb,
  new_data     jsonb,
  ip_address   text,
  created_at   timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE  audit_log          IS 'Journal d''audit immutable pour les operations sensibles';
COMMENT ON COLUMN audit_log.old_data IS 'Etat de la ligne avant modification (NULL pour INSERT)';
COMMENT ON COLUMN audit_log.new_data IS 'Etat de la ligne apres modification (NULL pour DELETE)';
