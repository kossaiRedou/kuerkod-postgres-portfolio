-- ============================================================================
-- Migration V001 — Schema initial Kuerkod v2
-- ============================================================================
-- Date    : 2025-12-01
-- Auteur  : Aibykalmaya
-- Action  : Creation du schema complet (15 tables + extensions + triggers)
-- Rollback: V001_rollback.sql
-- ============================================================================

BEGIN;

-- Extensions
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pgcrypto";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";

-- Fonction updated_at
CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Tables (ordre de dependance respecte)
-- Voir schema/03_tables.sql pour le detail complet

-- 1. profiles
CREATE TABLE profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  name text, avatar_url text, user_type text NOT NULL DEFAULT 'free',
  stripe_customer_id text, phone text, company text,
  auth_type text NOT NULL DEFAULT 'email', google_id text, facebook_id text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- 2. plans
CREATE TABLE plans (
  id serial PRIMARY KEY, name text NOT NULL UNIQUE, display_name text NOT NULL,
  price_monthly decimal(10,2) NOT NULL DEFAULT 0,
  price_yearly decimal(10,2) NOT NULL DEFAULT 0,
  stripe_price_id_monthly text, stripe_price_id_yearly text,
  features jsonb NOT NULL DEFAULT '{}', limits jsonb NOT NULL DEFAULT '{}',
  is_active boolean NOT NULL DEFAULT true, sort_order int NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- 3. subscriptions
CREATE TABLE subscriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  plan_id int NOT NULL REFERENCES plans(id) ON DELETE RESTRICT,
  stripe_subscription_id text, stripe_customer_id text,
  status text NOT NULL DEFAULT 'active',
  current_period_start timestamptz, current_period_end timestamptz,
  cancel_at_period_end boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- 4. user_limits
CREATE TABLE user_limits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL UNIQUE REFERENCES profiles(id) ON DELETE CASCADE,
  qr_code_limit int NOT NULL DEFAULT 5, qr_code_used int NOT NULL DEFAULT 0,
  dynamic_qr_limit int NOT NULL DEFAULT 0, dynamic_qr_used int NOT NULL DEFAULT 0,
  scan_limit_monthly int NOT NULL DEFAULT 100, scan_used_monthly int NOT NULL DEFAULT 0,
  collection_limit int NOT NULL DEFAULT 1, collection_used int NOT NULL DEFAULT 0,
  organization_limit int NOT NULL DEFAULT 0, member_limit int NOT NULL DEFAULT 0,
  bulk_limit int NOT NULL DEFAULT 0,
  can_export boolean NOT NULL DEFAULT false,
  can_customize_design boolean NOT NULL DEFAULT false,
  can_use_api boolean NOT NULL DEFAULT false,
  scan_count_reset_date timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- 5. qr_codes
CREATE TABLE qr_codes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  organization_id uuid, title text, content text NOT NULL,
  content_type text NOT NULL, short_url text NOT NULL UNIQUE,
  is_dynamic boolean NOT NULL DEFAULT false, is_active boolean NOT NULL DEFAULT true,
  scan_count int NOT NULL DEFAULT 0, image_url text,
  ecc_level text NOT NULL DEFAULT 'M', metadata jsonb DEFAULT '{}',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- 6. qr_styles
CREATE TABLE qr_styles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  qr_code_id uuid NOT NULL UNIQUE REFERENCES qr_codes(id) ON DELETE CASCADE,
  dot_type text, dot_color text, corner_square_type text, corner_square_color text,
  corner_dot_type text, corner_dot_color text,
  background_color text NOT NULL DEFAULT '#FFFFFF',
  logo_url text, logo_size decimal(5,2), logo_margin int,
  width int NOT NULL DEFAULT 300, height int NOT NULL DEFAULT 300,
  format text NOT NULL DEFAULT 'png', gradient jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- 7. qr_scans
CREATE TABLE qr_scans (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  qr_code_id uuid NOT NULL REFERENCES qr_codes(id) ON DELETE CASCADE,
  ip_hash text, country text, city text, region text,
  latitude decimal(9,6), longitude decimal(9,6),
  device_type text, browser text, os text, referer text, language text,
  is_unique boolean NOT NULL DEFAULT true,
  scanned_at timestamptz NOT NULL DEFAULT now()
);

-- 8-15. Collections, Organizations, Invitations, Notifications, Settings, API Keys
-- (voir schema/03_tables.sql pour le SQL complet)

CREATE TABLE qr_collections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  name text NOT NULL, description text, color text,
  is_default boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE qr_code_collections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  collection_id uuid NOT NULL REFERENCES qr_collections(id) ON DELETE CASCADE,
  qr_code_id uuid NOT NULL REFERENCES qr_codes(id) ON DELETE CASCADE,
  added_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (collection_id, qr_code_id)
);

CREATE TABLE organizations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL, slug text UNIQUE,
  owner_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  logo_url text, description text, status text NOT NULL DEFAULT 'active',
  settings jsonb DEFAULT '{}',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE qr_codes
  ADD CONSTRAINT fk_qr_codes_organization
  FOREIGN KEY (organization_id) REFERENCES organizations(id) ON DELETE SET NULL;

CREATE TABLE organization_members (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('owner', 'admin', 'member')),
  joined_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (organization_id, user_id)
);

CREATE TABLE invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  inviter_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  email text NOT NULL, role text NOT NULL DEFAULT 'member',
  token text NOT NULL UNIQUE,
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'accepted', 'declined', 'expired')),
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  type text NOT NULL, title text NOT NULL, message text, data jsonb,
  is_read boolean NOT NULL DEFAULT false,
  priority text NOT NULL DEFAULT 'normal',
  channel text NOT NULL DEFAULT 'in_app',
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE settings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  category text NOT NULL, key text NOT NULL, value jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, category, key)
);

CREATE TABLE api_keys (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  name text NOT NULL, key_hash text NOT NULL, prefix text NOT NULL,
  permissions jsonb DEFAULT '{}', status text NOT NULL DEFAULT 'active',
  last_used_at timestamptz, expires_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- 16. audit_log
CREATE TABLE audit_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES profiles(id) ON DELETE SET NULL,
  action text NOT NULL, table_name text NOT NULL,
  record_id uuid, old_data jsonb, new_data jsonb,
  ip_address inet, user_agent text,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Seed plans
INSERT INTO plans (name, display_name, price_monthly, price_yearly, sort_order, features, limits) VALUES
  ('free', 'Free', 0, 0, 0,
   '{"qr_static": true, "qr_dynamic": false, "analytics_basic": true}'::jsonb,
   '{"qr_codes": 5, "dynamic_qr": 0, "scans_monthly": 100, "collections": 1}'::jsonb),
  ('starter', 'Starter', 9.99, 99.99, 1,
   '{"qr_static": true, "qr_dynamic": true, "analytics_basic": true, "custom_design": true}'::jsonb,
   '{"qr_codes": 50, "dynamic_qr": 10, "scans_monthly": 5000, "collections": 5}'::jsonb),
  ('pro', 'Pro', 29.99, 299.99, 2,
   '{"qr_static": true, "qr_dynamic": true, "analytics_advanced": true, "api_access": true}'::jsonb,
   '{"qr_codes": 500, "dynamic_qr": 100, "scans_monthly": 50000, "collections": 50}'::jsonb),
  ('enterprise', 'Enterprise', 99.99, 999.99, 3,
   '{"qr_static": true, "qr_dynamic": true, "analytics_advanced": true, "sso": true}'::jsonb,
   '{"qr_codes": -1, "dynamic_qr": -1, "scans_monthly": -1, "collections": -1}'::jsonb);

COMMIT;
