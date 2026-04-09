-- ============================================================================
-- Types et enumerations personnalises
-- ============================================================================
-- Centralise les valeurs valides au niveau PostgreSQL plutot que de
-- s'appuyer sur des contraintes CHECK textuelles. Permet au moteur
-- de valider les donnees a l'insertion/mise a jour et facilite
-- la documentation automatique du schema.
-- ============================================================================

-- Type de contenu QR supporte par la plateforme
CREATE TYPE qr_content_type AS ENUM (
  'url',        -- Lien web
  'text',       -- Texte libre
  'email',      -- Adresse email (mailto:)
  'phone',      -- Numero de telephone (tel:)
  'sms',        -- Message SMS pre-rempli
  'wifi',       -- Configuration WiFi (SSID, mot de passe, chiffrement)
  'vcard',      -- Carte de contact virtuelle (vCard 4.0)
  'location'    -- Coordonnees GPS (geo:lat,lng)
);

-- Niveau de correction d'erreur pour la generation QR
CREATE TYPE qr_ecc_level AS ENUM ('L', 'M', 'Q', 'H');

-- Statut d'un abonnement Stripe
CREATE TYPE subscription_status AS ENUM (
  'active',       -- Abonnement en cours et paye
  'trialing',     -- Periode d'essai
  'past_due',     -- Paiement en retard
  'canceled',     -- Annule (acces jusqu'a fin de periode)
  'unpaid',       -- Impaye apres tentatives de recouvrement
  'incomplete'    -- Checkout non finalise
);

-- Roles au sein d'une organisation
CREATE TYPE org_role AS ENUM ('owner', 'admin', 'member');

-- Statut d'une invitation a une organisation
CREATE TYPE invitation_status AS ENUM ('pending', 'accepted', 'declined', 'expired');

-- Priorite des notifications
CREATE TYPE notification_priority AS ENUM ('low', 'normal', 'high', 'urgent');

-- Canal de notification
CREATE TYPE notification_channel AS ENUM ('in_app', 'email', 'push');

-- Statut d'une cle API
CREATE TYPE api_key_status AS ENUM ('active', 'inactive', 'revoked', 'expired');
