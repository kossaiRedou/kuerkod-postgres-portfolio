# Kuerkod — PostgreSQL Database Architecture

> Architecture de base de données PostgreSQL complète pour une plateforme SaaS de QR codes dynamiques, construite sur **Supabase** (PostgreSQL 15+).

Ce repository démontre mes compétences en administration et conception de bases de données PostgreSQL à travers un projet réel en production.

## Compétences démontrées

| Domaine | Techniques |
|---------|-----------|
| **Modélisation** | 16 tables normalisées, relations FK, contraintes CHECK, types JSONB |
| **Sécurité** | RLS multi-tenant (50+ policies), rôles Supabase, SECURITY DEFINER |
| **Performance** | Partitionnement RANGE, vues matérialisées, index partiels/GIN (pg_trgm) |
| **PL/pgSQL** | Triggers (audit, compteurs), fonctions RPC, cron jobs |
| **Migrations** | Versionnées (V001→V003), transactionnelles, rollback-safe |
| **Monitoring** | Requêtes de diagnostic, pg_stat_statements, health checks |
| **Testing** | Tests pgTAP (RLS, triggers, fonctions) |

## Architecture

```
┌──────────────────────────────────────────────────────────┐
│                    Supabase Platform                      │
│  ┌─────────┐  ┌──────────┐  ┌─────────┐  ┌───────────┐ │
│  │  Auth    │  │ PostgREST│  │ Storage │  │ Realtime  │ │
│  │(auth.users)│ │  (API)   │  │(buckets)│  │(websocket)│ │
│  └────┬─────┘  └────┬─────┘  └────┬────┘  └─────┬─────┘ │
│       │              │             │              │       │
│  ┌────▼──────────────▼─────────────▼──────────────▼────┐ │
│  │              PostgreSQL 15+ (RLS enabled)           │ │
│  │  ┌──────────┐ ┌──────────┐ ┌───────────────────┐   │ │
│  │  │ profiles │ │ qr_codes │ │ qr_scans          │   │ │
│  │  │ plans    │ │ qr_styles│ │ (partitioned/month)│   │ │
│  │  │ subs     │ │ collections│ │                   │   │ │
│  │  │ limits   │ │ orgs     │ │ mv_daily_stats    │   │ │
│  │  └──────────┘ └──────────┘ └───────────────────┘   │ │
│  │                                                     │ │
│  │  Row Level Security → auth.uid() per-row filtering  │ │
│  └─────────────────────────────────────────────────────┘ │
└──────────────────────────────────────────────────────────┘
```

## Diagramme ERD

```mermaid
erDiagram
    auth_users ||--|| profiles : "1:1 (trigger)"
    profiles ||--o{ qr_codes : "owns"
    profiles ||--o{ subscriptions : "has"
    profiles ||--|| user_limits : "1:1 quotas"
    profiles ||--o{ qr_collections : "owns"
    profiles ||--o{ organizations : "owns"
    profiles ||--o{ notifications : "receives"
    profiles ||--o{ settings : "configures"
    profiles ||--o{ api_keys : "manages"

    plans ||--o{ subscriptions : "tier"

    qr_codes ||--|| qr_styles : "1:1 design"
    qr_codes ||--o{ qr_scans : "tracked"
    qr_codes }o--o{ qr_collections : "via junction"

    organizations ||--o{ organization_members : "has"
    organizations ||--o{ invitations : "sends"
    organizations ||--o{ qr_codes : "org-level"

    profiles ||--o{ organization_members : "joins"

    profiles {
        uuid id PK "= auth.users.id"
        text name
        text user_type "free|starter|pro|enterprise"
        text stripe_customer_id
        text auth_type "email|google|facebook"
    }

    qr_codes {
        uuid id PK
        uuid user_id FK
        text content
        text content_type "url|vcard|wifi|text|email|sms"
        text short_url UK "redirect key"
        boolean is_dynamic
        int scan_count "denormalized counter"
    }

    qr_scans {
        uuid id PK
        uuid qr_code_id FK
        text country
        text device_type "mobile|desktop|tablet"
        boolean is_unique
        timestamptz scanned_at "partition key"
    }

    qr_styles {
        uuid id PK
        uuid qr_code_id FK "UNIQUE"
        text dot_type "square|rounded|dots|classy"
        text dot_color
        jsonb gradient
    }

    plans {
        serial id PK
        text name UK
        decimal price_monthly
        jsonb features
        jsonb limits "quotas par plan"
    }

    user_limits {
        uuid id PK
        uuid user_id FK "UNIQUE"
        int qr_code_limit
        int qr_code_used
        int scan_limit_monthly
        int scan_used_monthly
    }
```

## Structure du repository

```
kuerkod-postgres-portfolio/
├── schema/
│   ├── 01_extensions.sql        # pgcrypto, uuid-ossp, pg_trgm
│   ├── 02_types_enums.sql       # Types personnalisés et enums
│   ├── 03_tables.sql            # 16 tables avec COMMENT ON, CHECK
│   ├── 04_indexes.sql           # Stratégie d'indexation justifiée
│   └── 05_triggers.sql          # updated_at, audit, compteurs
├── security/
│   ├── roles.sql                # Rôles Supabase et GRANT par table
│   ├── rls_policies.sql         # 50+ policies RLS documentées
│   └── storage_policies.sql     # Buckets Supabase Storage + policies
├── functions/
│   ├── increment_scan_count.sql # Compteur atomique de scans
│   ├── get_user_analytics.sql   # Dashboard analytics (1 RPC call)
│   ├── cleanup_expired.sql      # Cron jobs de maintenance
│   ├── search_qr_codes.sql      # Recherche full-text pg_trgm
│   └── sync_subscription_limits.sql # Sync plan Stripe → quotas
├── performance/
│   ├── partitioning.sql         # Partitionnement mensuel qr_scans
│   ├── materialized_views.sql   # Vues matérialisées pour dashboards
│   └── explain_plans.md         # EXPLAIN ANALYZE des requêtes critiques
├── migrations/
│   ├── V001_initial_schema.sql  # Schema complet transactionnel
│   ├── V002_rls_policies.sql    # RLS + helper functions
│   └── V003_storage_policies.sql # Buckets + storage RLS
├── seed/
│   └── dev_data.sql             # Données réalistes pour dev/staging
├── monitoring/
│   ├── slow_queries.sql         # Diagnostic pg_stat_statements
│   └── table_stats.sql          # Vues admin + health check function
├── tests/
│   └── pgTAP/
│       └── test_rls.sql         # Tests unitaires RLS et triggers
└── docs/
    ├── README.md                # Ce fichier
    └── architecture.md          # Décisions d'architecture détaillées
```

## Points forts techniques

### 1. Sécurité multi-tenant (RLS)
Chaque table est protégée par Row Level Security. Les données sont isolées par `auth.uid()` sans aucune logique de filtrage côté application :

```sql
-- L'utilisateur ne voit QUE ses propres QR codes
CREATE POLICY "qr_codes_select_own"
  ON qr_codes FOR SELECT
  USING (user_id = auth.uid());

-- Les membres d'une org voient les QR de l'org (via SECURITY DEFINER)
CREATE POLICY "qr_codes_select_org_member"
  ON qr_codes FOR SELECT
  USING (organization_id IS NOT NULL AND is_org_member(organization_id));
```

### 2. Performance haute volumétrie
La table `qr_scans` (millions de lignes) est partitionnée par mois :

```sql
CREATE TABLE qr_scans_partitioned (...) PARTITION BY RANGE (scanned_at);
-- Partition pruning automatique : seul le mois courant est scanné
```

Les vues matérialisées pré-calculent les agrégations du dashboard (refresh toutes les 15 min).

### 3. Fonctions RPC avancées
Un seul appel RPC remplace 6+ requêtes côté client :

```sql
SELECT get_user_analytics('user-uuid');
-- → { total_qr_codes, total_scans, scans_today, top_qr_codes, devices, countries, daily_scans }
```

### 4. Audit automatique
Toutes les opérations sensibles sont tracées via un trigger générique :

```sql
CREATE TRIGGER trg_audit_qr_codes
  AFTER INSERT OR UPDATE OR DELETE ON qr_codes
  FOR EACH ROW EXECUTE FUNCTION audit_trigger_func();
-- → Enregistre old_data, new_data, user_id, timestamp dans audit_log
```

## Stack technique

- **PostgreSQL 15+** via Supabase (managed)
- **Extensions** : pgcrypto, uuid-ossp, pg_trgm
- **Auth** : Supabase Auth (JWT → `auth.uid()`)
- **API** : PostgREST (auto-generated REST) + RPC functions
- **Frontend** : Next.js 16 (App Router, TypeScript)
- **Paiement** : Stripe (webhooks → `sync_subscription_limits()`)

## Exécution locale

```bash
# Avec Supabase CLI
supabase start
supabase db reset  # Applique les migrations + seed

# Ou manuellement
psql -h localhost -p 54322 -U postgres -d postgres \
  -f migrations/V001_initial_schema.sql \
  -f migrations/V002_rls_policies.sql \
  -f migrations/V003_storage_policies.sql \
  -f seed/dev_data.sql
```

## Auteur

**Aibykalmaya** — Développeur Full-Stack & Administration PostgreSQL
