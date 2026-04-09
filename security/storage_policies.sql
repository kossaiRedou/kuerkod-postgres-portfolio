-- ============================================================================
-- Supabase Storage — Buckets et policies RLS
-- ============================================================================
-- Supabase Storage utilise des policies RLS sur la table storage.objects.
-- Chaque bucket a ses propres regles basees sur le path de l'objet.
-- Convention : user_id/filename — isolation par dossier utilisateur.
-- ============================================================================

-- ============================================================================
-- 1. Creation des buckets
-- ============================================================================

-- Bucket pour les images QR generees (public — partage via URL)
INSERT INTO storage.buckets (id, name, public)
VALUES ('qr-images', 'qr-images', true)
ON CONFLICT (id) DO NOTHING;

-- Bucket pour les avatars utilisateurs (public — affichage profil)
INSERT INTO storage.buckets (id, name, public)
VALUES ('avatars', 'avatars', true)
ON CONFLICT (id) DO NOTHING;

-- ============================================================================
-- 2. Policies pour qr-images
-- ============================================================================
-- Structure de stockage : qr-images/{user_id}/{short_url}.{format}
-- Le premier segment du path est le user_id (isolation).

-- Upload : utilisateurs authentifies dans leur propre dossier
CREATE POLICY "qr_images_insert_own"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'qr-images'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

-- Mise a jour : propres fichiers uniquement
CREATE POLICY "qr_images_update_own"
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (
    bucket_id = 'qr-images'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

-- Suppression : propres fichiers uniquement
CREATE POLICY "qr_images_delete_own"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'qr-images'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

-- Lecture publique (le bucket est public pour le partage de QR)
CREATE POLICY "qr_images_select_public"
  ON storage.objects FOR SELECT
  TO public
  USING (bucket_id = 'qr-images');

-- ============================================================================
-- 3. Policies pour avatars
-- ============================================================================
-- Structure : avatars/{user_id}/{filename}

CREATE POLICY "avatars_insert_own"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

CREATE POLICY "avatars_update_own"
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

CREATE POLICY "avatars_delete_own"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

CREATE POLICY "avatars_select_public"
  ON storage.objects FOR SELECT
  TO public
  USING (bucket_id = 'avatars');

-- ============================================================================
-- Notes de securite
-- ============================================================================
-- • storage.foldername(name) retourne un tableau des segments du path.
--   [1] = premier segment = le user_id.
-- • Un utilisateur ne peut PAS ecrire dans le dossier d'un autre.
-- • La lecture est publique car les QR et avatars sont partages par URL.
-- • Pour un bucket prive, remplacer TO public par TO authenticated
--   et ajouter un check foldername.
