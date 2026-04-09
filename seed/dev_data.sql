-- ============================================================================
-- Donnees de developpement — Seed pour environnement local/staging
-- ============================================================================
-- ATTENTION : ne JAMAIS executer en production !
-- Ce fichier cree des utilisateurs fictifs avec des donnees realistes
-- pour tester toutes les fonctionnalites de l'application.
-- ============================================================================

BEGIN;

-- ============================================================================
-- 1. Utilisateurs fictifs (insertes dans profiles, pas auth.users)
-- ============================================================================
-- En dev, on insere directement dans profiles (auth.users est gere par Supabase).
-- Les UUIDs sont fixes pour faciliter les tests reproductibles.

INSERT INTO profiles (id, name, avatar_url, user_type, company) VALUES
  ('11111111-1111-1111-1111-111111111111', 'Alice Martin',    NULL, 'pro',        'TechCorp'),
  ('22222222-2222-2222-2222-222222222222', 'Bob Dupont',      NULL, 'starter',    'StartupX'),
  ('33333333-3333-3333-3333-333333333333', 'Charlie Leroy',   NULL, 'free',       NULL),
  ('44444444-4444-4444-4444-444444444444', 'Diana Moreau',    NULL, 'enterprise', 'BigEnterprise'),
  ('55555555-5555-5555-5555-555555555555', 'Eve Bernard',     NULL, 'free',       NULL);

-- ============================================================================
-- 2. User limits (correspondant aux plans)
-- ============================================================================

INSERT INTO user_limits (user_id, qr_code_limit, dynamic_qr_limit, scan_limit_monthly, collection_limit, can_export, can_customize_design, can_use_api, scan_count_reset_date) VALUES
  ('11111111-1111-1111-1111-111111111111', 500, 100, 50000, 50, true, true, true,   '2026-05-01'),
  ('22222222-2222-2222-2222-222222222222', 50,  10,  5000,  5,  true, true, false,  '2026-05-01'),
  ('33333333-3333-3333-3333-333333333333', 5,   0,   100,   1,  false, false, false, '2026-05-01'),
  ('44444444-4444-4444-4444-444444444444', -1,  -1,  -1,    -1, true, true, true,   '2026-05-01'),
  ('55555555-5555-5555-5555-555555555555', 5,   0,   100,   1,  false, false, false, '2026-05-01');

-- ============================================================================
-- 3. QR codes variés
-- ============================================================================

INSERT INTO qr_codes (id, user_id, title, content, content_type, short_url, is_dynamic, scan_count) VALUES
  -- Alice (Pro) — 6 QR codes, mix statique/dynamique
  ('aaaaaaaa-0001-0001-0001-000000000001', '11111111-1111-1111-1111-111111111111',
   'Site corporate TechCorp', 'https://techcorp.com', 'url', 'tc_corp01', true, 1523),
  ('aaaaaaaa-0001-0001-0001-000000000002', '11111111-1111-1111-1111-111111111111',
   'Menu restaurant partenaire', 'https://restaurant-partner.com/menu', 'url', 'tc_menu02', true, 842),
  ('aaaaaaaa-0001-0001-0001-000000000003', '11111111-1111-1111-1111-111111111111',
   'Carte de visite Alice', 'BEGIN:VCARD\nVERSION:3.0\nFN:Alice Martin\nORG:TechCorp\nTEL:+33612345678\nEMAIL:alice@techcorp.com\nEND:VCARD', 'vcard', 'tc_vcard03', false, 267),
  ('aaaaaaaa-0001-0001-0001-000000000004', '11111111-1111-1111-1111-111111111111',
   'WiFi Bureau TechCorp', 'WIFI:T:WPA;S:TechCorp-5G;P:s3cur3P@ss;;', 'wifi', 'tc_wifi04', false, 89),
  ('aaaaaaaa-0001-0001-0001-000000000005', '11111111-1111-1111-1111-111111111111',
   'Promo Black Friday', 'https://techcorp.com/promo/bf2025', 'url', 'tc_promo05', true, 3102),
  ('aaaaaaaa-0001-0001-0001-000000000006', '11111111-1111-1111-1111-111111111111',
   'Formulaire feedback', 'https://forms.techcorp.com/feedback', 'url', 'tc_feed06', true, 156),

  -- Bob (Starter) — 3 QR codes
  ('bbbbbbbb-0002-0002-0002-000000000001', '22222222-2222-2222-2222-222222222222',
   'Landing page StartupX', 'https://startupx.io', 'url', 'sx_land01', true, 445),
  ('bbbbbbbb-0002-0002-0002-000000000002', '22222222-2222-2222-2222-222222222222',
   'App Store link', 'https://apps.apple.com/app/startupx/id123456', 'url', 'sx_app02', false, 312),
  ('bbbbbbbb-0002-0002-0002-000000000003', '22222222-2222-2222-2222-222222222222',
   'Carte Bob', 'BEGIN:VCARD\nVERSION:3.0\nFN:Bob Dupont\nORG:StartupX\nEMAIL:bob@startupx.io\nEND:VCARD', 'vcard', 'sx_vcard03', false, 78),

  -- Charlie (Free) — 2 QR codes
  ('cccccccc-0003-0003-0003-000000000001', '33333333-3333-3333-3333-333333333333',
   'Mon portfolio', 'https://charlie-dev.github.io', 'url', 'ch_port01', false, 23),
  ('cccccccc-0003-0003-0003-000000000002', '33333333-3333-3333-3333-333333333333',
   'LinkedIn Charlie', 'https://linkedin.com/in/charlieleroy', 'url', 'ch_link02', false, 15);

-- ============================================================================
-- 4. Styles QR (pour les QR d'Alice)
-- ============================================================================

INSERT INTO qr_styles (qr_code_id, dot_type, dot_color, corner_square_type, corner_square_color, background_color, width, height, format) VALUES
  ('aaaaaaaa-0001-0001-0001-000000000001', 'rounded', '#1a1a2e', 'extra-rounded', '#16213e', '#ffffff', 400, 400, 'png'),
  ('aaaaaaaa-0001-0001-0001-000000000003', 'dots', '#2d3436', 'dot', '#0984e3', '#dfe6e9', 350, 350, 'svg'),
  ('aaaaaaaa-0001-0001-0001-000000000005', 'classy-rounded', '#e17055', 'extra-rounded', '#d63031', '#ffeaa7', 500, 500, 'png');

-- ============================================================================
-- 5. Scans realistes (distribution sur 30 jours)
-- ============================================================================

-- Fonction helper pour generer des scans aleatoires
DO $$
DECLARE
  qr_id uuid;
  scan_count int;
  i int;
  random_country text;
  countries text[] := ARRAY['FR', 'US', 'DE', 'GB', 'ES', 'IT', 'CA', 'BE', 'CH', 'MA'];
  devices text[] := ARRAY['mobile', 'desktop', 'tablet'];
  browsers text[] := ARRAY['Chrome', 'Safari', 'Firefox', 'Edge', 'Samsung Internet'];
  oses text[] := ARRAY['Android', 'iOS', 'Windows', 'macOS', 'Linux'];
BEGIN
  -- Generer 200 scans pour le QR "Promo Black Friday" (le plus populaire)
  FOR i IN 1..200 LOOP
    INSERT INTO qr_scans (qr_code_id, country, device_type, browser, os, is_unique, scanned_at)
    VALUES (
      'aaaaaaaa-0001-0001-0001-000000000005',
      countries[1 + floor(random() * array_length(countries, 1))::int],
      devices[1 + floor(random() * 3)::int],
      browsers[1 + floor(random() * 5)::int],
      oses[1 + floor(random() * 5)::int],
      random() > 0.3,  -- 70% sont uniques
      now() - (random() * interval '30 days')
    );
  END LOOP;

  -- 80 scans pour "Site corporate"
  FOR i IN 1..80 LOOP
    INSERT INTO qr_scans (qr_code_id, country, device_type, browser, os, is_unique, scanned_at)
    VALUES (
      'aaaaaaaa-0001-0001-0001-000000000001',
      countries[1 + floor(random() * array_length(countries, 1))::int],
      devices[1 + floor(random() * 3)::int],
      browsers[1 + floor(random() * 5)::int],
      oses[1 + floor(random() * 5)::int],
      random() > 0.4,
      now() - (random() * interval '30 days')
    );
  END LOOP;

  -- 30 scans pour "Landing StartupX"
  FOR i IN 1..30 LOOP
    INSERT INTO qr_scans (qr_code_id, country, device_type, browser, os, is_unique, scanned_at)
    VALUES (
      'bbbbbbbb-0002-0002-0002-000000000001',
      countries[1 + floor(random() * 5)::int],
      devices[1 + floor(random() * 3)::int],
      browsers[1 + floor(random() * 5)::int],
      oses[1 + floor(random() * 5)::int],
      random() > 0.3,
      now() - (random() * interval '14 days')
    );
  END LOOP;
END $$;

-- ============================================================================
-- 6. Collections
-- ============================================================================

INSERT INTO qr_collections (id, user_id, name, description, color, is_default) VALUES
  ('coll0001-0001-0001-0001-000000000001', '11111111-1111-1111-1111-111111111111',
   'Marketing', 'QR codes pour les campagnes marketing', '#e17055', false),
  ('coll0001-0001-0001-0001-000000000002', '11111111-1111-1111-1111-111111111111',
   'Corporate', 'QR codes internes TechCorp', '#0984e3', true),
  ('coll0002-0002-0002-0002-000000000001', '22222222-2222-2222-2222-222222222222',
   'StartupX', 'Tous les QR de la startup', '#00b894', true);

INSERT INTO qr_code_collections (collection_id, qr_code_id) VALUES
  ('coll0001-0001-0001-0001-000000000001', 'aaaaaaaa-0001-0001-0001-000000000005'),
  ('coll0001-0001-0001-0001-000000000001', 'aaaaaaaa-0001-0001-0001-000000000002'),
  ('coll0001-0001-0001-0001-000000000002', 'aaaaaaaa-0001-0001-0001-000000000001'),
  ('coll0001-0001-0001-0001-000000000002', 'aaaaaaaa-0001-0001-0001-000000000004'),
  ('coll0002-0002-0002-0002-000000000001', 'bbbbbbbb-0002-0002-0002-000000000001');

-- ============================================================================
-- 7. Organisation (Alice en owner, Bob en membre)
-- ============================================================================

INSERT INTO organizations (id, name, slug, owner_id, description, status) VALUES
  ('org00001-0001-0001-0001-000000000001', 'TechCorp Team', 'techcorp',
   '11111111-1111-1111-1111-111111111111', 'Equipe QR de TechCorp', 'active');

INSERT INTO organization_members (organization_id, user_id, role) VALUES
  ('org00001-0001-0001-0001-000000000001', '11111111-1111-1111-1111-111111111111', 'owner'),
  ('org00001-0001-0001-0001-000000000001', '22222222-2222-2222-2222-222222222222', 'member');

-- ============================================================================
-- 8. Notifications
-- ============================================================================

INSERT INTO notifications (user_id, type, title, message, is_read, priority, created_at) VALUES
  ('11111111-1111-1111-1111-111111111111', 'scan_milestone', '1000 scans atteints !',
   'Votre QR "Promo Black Friday" a atteint 1000 scans.', false, 'normal', now() - interval '2 days'),
  ('11111111-1111-1111-1111-111111111111', 'system', 'Bienvenue sur Kuerkod Pro',
   'Votre abonnement Pro est maintenant actif.', true, 'normal', now() - interval '30 days'),
  ('22222222-2222-2222-2222-222222222222', 'org_invite', 'Invitation TechCorp',
   'Alice vous a invite a rejoindre TechCorp Team.', true, 'high', now() - interval '15 days');

COMMIT;
