-- ============================================================================
-- Extensions PostgreSQL requises
-- ============================================================================
-- uuid-ossp   : generation d'UUID v4 (identifiants uniques universels)
-- pgcrypto    : fonctions cryptographiques (hachage, generation aleatoire)
-- pg_trgm     : recherche par similarite et full-text trigrams
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pgcrypto";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";
