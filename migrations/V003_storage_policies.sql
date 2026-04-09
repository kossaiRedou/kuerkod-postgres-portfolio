-- ============================================================================
-- Migration V003 — Supabase Storage buckets + RLS policies
-- ============================================================================
-- Date    : 2025-12-10
-- Auteur  : Aibykalmaya
-- Depends : V002_rls_policies.sql
-- Action  : Cree les buckets qr-images et avatars avec policies d'acces
-- ============================================================================

BEGIN;

-- Buckets
INSERT INTO storage.buckets (id, name, public)
VALUES ('qr-images', 'qr-images', true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO storage.buckets (id, name, public)
VALUES ('avatars', 'avatars', true)
ON CONFLICT (id) DO NOTHING;

-- qr-images policies
CREATE POLICY "qr_images_insert_own" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'qr-images' AND (storage.foldername(name))[1] = auth.uid()::text);

CREATE POLICY "qr_images_update_own" ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'qr-images' AND (storage.foldername(name))[1] = auth.uid()::text);

CREATE POLICY "qr_images_delete_own" ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'qr-images' AND (storage.foldername(name))[1] = auth.uid()::text);

CREATE POLICY "qr_images_select_public" ON storage.objects FOR SELECT TO public
  USING (bucket_id = 'qr-images');

-- avatars policies
CREATE POLICY "avatars_insert_own" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text);

CREATE POLICY "avatars_update_own" ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text);

CREATE POLICY "avatars_delete_own" ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text);

CREATE POLICY "avatars_select_public" ON storage.objects FOR SELECT TO public
  USING (bucket_id = 'avatars');

COMMIT;
