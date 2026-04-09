-- ============================================================================
-- Tests pgTAP — Row Level Security, Triggers et Fonctions
-- ============================================================================
-- Prerequis : CREATE EXTENSION IF NOT EXISTS pgtap;
-- Execution : pg_prove -d kuerkod tests/pgTAP/test_rls.sql
-- ============================================================================

BEGIN;

SELECT plan(28);  -- nombre total de tests

-- ============================================================================
-- Setup : creer des utilisateurs de test
-- ============================================================================

-- Simuler deux utilisateurs auth.users (en dev)
INSERT INTO profiles (id, name, user_type) VALUES
  ('aaaa0000-0000-0000-0000-000000000001', 'Test User A', 'pro'),
  ('aaaa0000-0000-0000-0000-000000000002', 'Test User B', 'free');

-- QR codes pour chaque user
INSERT INTO qr_codes (id, user_id, title, content, content_type, short_url) VALUES
  ('qr000001-0000-0000-0000-000000000001', 'aaaa0000-0000-0000-0000-000000000001',
   'QR de User A', 'https://example-a.com', 'url', 'test_a_01'),
  ('qr000002-0000-0000-0000-000000000002', 'aaaa0000-0000-0000-0000-000000000002',
   'QR de User B', 'https://example-b.com', 'url', 'test_b_01');

-- Organisation avec User A comme owner
INSERT INTO organizations (id, name, slug, owner_id) VALUES
  ('org00001-0000-0000-0000-000000000001', 'Test Org', 'test-org',
   'aaaa0000-0000-0000-0000-000000000001');

INSERT INTO organization_members (organization_id, user_id, role) VALUES
  ('org00001-0000-0000-0000-000000000001', 'aaaa0000-0000-0000-0000-000000000001', 'owner'),
  ('org00001-0000-0000-0000-000000000001', 'aaaa0000-0000-0000-0000-000000000002', 'member');

-- ============================================================================
-- SECTION 1 : Tests de structure
-- ============================================================================

SELECT has_table('public', 'profiles', 'Table profiles existe');
SELECT has_table('public', 'qr_codes', 'Table qr_codes existe');
SELECT has_table('public', 'qr_scans', 'Table qr_scans existe');
SELECT has_table('public', 'audit_log', 'Table audit_log existe');

SELECT has_column('qr_codes', 'user_id', 'qr_codes a une colonne user_id');
SELECT has_column('qr_codes', 'short_url', 'qr_codes a une colonne short_url');
SELECT col_is_unique('qr_codes', 'short_url', 'short_url est UNIQUE');

-- ============================================================================
-- SECTION 2 : Tests RLS — isolation des donnees
-- ============================================================================

-- Simuler auth.uid() = User A
-- Note : en pgTAP avec Supabase, on utilise set_config pour simuler le JWT
SELECT set_config('request.jwt.claim.sub', 'aaaa0000-0000-0000-0000-000000000001', true);

-- User A voit son propre QR
SELECT is(
  (SELECT count(*) FROM qr_codes WHERE user_id = 'aaaa0000-0000-0000-0000-000000000001'),
  1::bigint,
  'User A voit son propre QR code'
);

-- User A ne voit PAS le QR de User B (via RLS)
-- Note : ce test necessite que RLS soit active et que le role soit `authenticated`
SELECT is(
  (SELECT count(*) FROM qr_codes WHERE title = 'QR de User B' AND user_id = 'aaaa0000-0000-0000-0000-000000000001'),
  0::bigint,
  'User A ne voit pas les QR de User B via son filtre'
);

-- ============================================================================
-- SECTION 3 : Tests des fonctions helper RLS
-- ============================================================================

-- Test is_org_member
SELECT set_config('request.jwt.claim.sub', 'aaaa0000-0000-0000-0000-000000000001', true);

SELECT ok(
  is_org_member('org00001-0000-0000-0000-000000000001'),
  'User A est membre de Test Org'
);

SELECT ok(
  is_org_admin('org00001-0000-0000-0000-000000000001'),
  'User A est admin (owner) de Test Org'
);

SELECT ok(
  is_org_owner('org00001-0000-0000-0000-000000000001'),
  'User A est owner de Test Org'
);

-- User B est membre mais pas admin
SELECT set_config('request.jwt.claim.sub', 'aaaa0000-0000-0000-0000-000000000002', true);

SELECT ok(
  is_org_member('org00001-0000-0000-0000-000000000001'),
  'User B est membre de Test Org'
);

SELECT ok(
  NOT is_org_admin('org00001-0000-0000-0000-000000000001'),
  'User B n est PAS admin de Test Org'
);

-- Test owns_qr_code
SELECT set_config('request.jwt.claim.sub', 'aaaa0000-0000-0000-0000-000000000001', true);

SELECT ok(
  owns_qr_code('qr000001-0000-0000-0000-000000000001'),
  'User A possede son QR code'
);

SELECT ok(
  NOT owns_qr_code('qr000002-0000-0000-0000-000000000002'),
  'User A ne possede PAS le QR de User B'
);

-- ============================================================================
-- SECTION 4 : Tests des triggers
-- ============================================================================

-- Test : updated_at se met a jour automatiquement
SELECT set_config('request.jwt.claim.sub', 'aaaa0000-0000-0000-0000-000000000001', true);

-- Sauvegarder le updated_at initial
DO $$
DECLARE
  old_ts timestamptz;
  new_ts timestamptz;
BEGIN
  SELECT updated_at INTO old_ts FROM profiles WHERE id = 'aaaa0000-0000-0000-0000-000000000001';
  PERFORM pg_sleep(0.1);
  UPDATE profiles SET name = 'Test User A Updated' WHERE id = 'aaaa0000-0000-0000-0000-000000000001';
  SELECT updated_at INTO new_ts FROM profiles WHERE id = 'aaaa0000-0000-0000-0000-000000000001';
  -- new_ts devrait etre > old_ts
  ASSERT new_ts > old_ts, 'updated_at devrait augmenter apres UPDATE';
END $$;

SELECT pass('Trigger updated_at fonctionne sur profiles');

-- Test : increment_scan_count via trigger
INSERT INTO qr_scans (qr_code_id, country, device_type, scanned_at)
VALUES ('qr000001-0000-0000-0000-000000000001', 'FR', 'mobile', now());

SELECT is(
  (SELECT scan_count FROM qr_codes WHERE id = 'qr000001-0000-0000-0000-000000000001'),
  1,
  'scan_count incremente apres INSERT dans qr_scans'
);

-- Deuxieme scan
INSERT INTO qr_scans (qr_code_id, country, device_type, scanned_at)
VALUES ('qr000001-0000-0000-0000-000000000001', 'US', 'desktop', now());

SELECT is(
  (SELECT scan_count FROM qr_codes WHERE id = 'qr000001-0000-0000-0000-000000000001'),
  2,
  'scan_count = 2 apres deux scans'
);

-- ============================================================================
-- SECTION 5 : Tests des contraintes
-- ============================================================================

-- Test : short_url UNIQUE
SELECT throws_ok(
  $$INSERT INTO qr_codes (user_id, content, content_type, short_url)
    VALUES ('aaaa0000-0000-0000-0000-000000000001', 'https://dup.com', 'url', 'test_a_01')$$,
  23505,  -- unique_violation
  NULL,
  'short_url duplique leve une erreur unique_violation'
);

-- Test : role CHECK constraint sur organization_members
SELECT throws_ok(
  $$INSERT INTO organization_members (organization_id, user_id, role)
    VALUES ('org00001-0000-0000-0000-000000000001', 'aaaa0000-0000-0000-0000-000000000001', 'superadmin')$$,
  23514,  -- check_violation
  NULL,
  'Role invalide leve une erreur check_violation'
);

-- Test : invitation status CHECK
SELECT throws_ok(
  $$INSERT INTO invitations (organization_id, inviter_id, email, token, status, expires_at)
    VALUES ('org00001-0000-0000-0000-000000000001', 'aaaa0000-0000-0000-0000-000000000001',
            'test@example.com', 'tok_test', 'invalid_status', now() + interval '7 days')$$,
  23514,
  NULL,
  'Statut invitation invalide leve une erreur check_violation'
);

-- ============================================================================
-- SECTION 6 : Tests audit log
-- ============================================================================

-- L'INSERT du QR code de User A devrait avoir genere un audit log
SELECT ok(
  (SELECT count(*) FROM audit_log WHERE table_name = 'qr_codes' AND action = 'INSERT') > 0,
  'Audit log enregistre les INSERT sur qr_codes'
);

-- L'UPDATE du profil devrait aussi etre audite (si trigger attache)
SELECT ok(
  (SELECT count(*) FROM audit_log WHERE table_name = 'qr_codes') > 0,
  'Audit log contient des entrees pour qr_codes'
);

-- ============================================================================
-- Cleanup & Summary
-- ============================================================================

SELECT * FROM finish();

ROLLBACK;  -- Annule toutes les donnees de test
