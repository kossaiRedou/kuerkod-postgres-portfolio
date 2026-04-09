# Décisions d'architecture — Base de données Kuerkod

## 1. Pourquoi Supabase (PostgreSQL managé) ?

| Critère | Supabase | Firebase | PlanetScale |
|---------|----------|----------|-------------|
| SQL standard | PostgreSQL 15 | NoSQL (Firestore) | MySQL (Vitess) |
| Row Level Security | Natif | Rules (limité) | Non |
| Temps réel | WebSocket natif | Oui | Non |
| Self-host possible | Oui (Docker) | Non | Non |
| Extensions | pg_trgm, pgcrypto... | Non | Limité |

**Décision** : Supabase permet de garder toute la logique de sécurité côté base (RLS) au lieu de la dupliquer dans l'API. Le modèle relationnel est adapté aux jointures complexes (analytics, organisations multi-membres).

## 2. Modèle de données

### 2.1 Choix : `uuid` vs `serial` pour les PKs

- **Tables principales** (`profiles`, `qr_codes`, etc.) : `uuid` via `gen_random_uuid()`
  - Avantage : pas de collision lors des merges multi-environnement
  - Avantage : pas d'exposition d'IDs séquentiels (sécurité)
  - Trade-off : index B-tree légèrement plus large (16 bytes vs 4 bytes)

- **Table `plans`** : `serial` (entier auto-incrémenté)
  - Justification : table de référence avec peu de lignes (4), pas de risque de collision

### 2.2 Choix : JSONB pour `features` et `limits` dans `plans`

```sql
features jsonb NOT NULL DEFAULT '{}'
limits   jsonb NOT NULL DEFAULT '{}'
```

**Pourquoi pas des colonnes séparées ?**
- Les features/limites évoluent fréquemment (nouveau quota = ALTER TABLE + migration)
- JSONB permet d'ajouter un nouveau quota sans migration
- Les opérateurs JSONB (`->>`, `@>`) sont performants avec index GIN

**Quand NE PAS utiliser JSONB :**
- Données structurées avec des relations (→ tables séparées)
- Données sur lesquelles on JOIN fréquemment
- Données nécessitant des contraintes CHECK complexes

### 2.3 Choix : Compteur dénormalisé `scan_count`

```sql
-- qr_codes.scan_count est un compteur dénormalisé
-- Au lieu de : SELECT count(*) FROM qr_scans WHERE qr_code_id = ?
```

**Justification** : Le `count(*)` sur `qr_scans` (millions de lignes) est O(n). Le compteur dénormalisé est O(1). Le trigger `increment_scan_count()` maintient la cohérence.

**Risque** : dérive du compteur en cas de suppression manuelle de scans. Mitigé par l'audit log et la possibilité de recalculer.

## 3. Sécurité

### 3.1 Architecture RLS multi-couche

```
Requête client (JWT)
    │
    ▼
PostgREST (vérifie le JWT, définit auth.uid())
    │
    ▼
PostgreSQL RLS (filtre automatiquement les lignes)
    │
    ├── Tables simples : user_id = auth.uid()
    │
    └── Tables org : is_org_member(organization_id)
                     │
                     └── SECURITY DEFINER function
                         (accède à organization_members)
```

**Avantage** : même si le code frontend a un bug, les données des autres utilisateurs sont inaccessibles au niveau SQL.

### 3.2 Pourquoi SECURITY DEFINER ?

Les policies RLS s'exécutent avec les droits de l'appelant (`authenticated`). Pour vérifier le membership dans une organisation, il faudrait que `authenticated` ait accès à `organization_members` — ce qui exposerait la table.

Solution : les fonctions helper (`is_org_member`, `is_org_admin`) sont `SECURITY DEFINER` = elles s'exécutent avec les droits du créateur (superuser), permettant la sous-requête sans exposer la table.

```sql
-- SET search_path = public : prévient les attaques par manipulation du search_path
CREATE FUNCTION is_org_member(org_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$ ... $$;
```

### 3.3 Storage : isolation par dossier

```
qr-images/
├── {user_id_1}/
│   ├── abc123.png
│   └── def456.svg
├── {user_id_2}/
│   └── ghi789.png
```

La policy vérifie que `(storage.foldername(name))[1] = auth.uid()::text` — un utilisateur ne peut écrire que dans son propre dossier.

## 4. Performance

### 4.1 Partitionnement de `qr_scans`

**Problème** : Les requêtes analytics filtrent presque toujours par plage de dates. Sans partitionnement, PostgreSQL scanne toute la table.

**Solution** : RANGE partitioning par mois sur `scanned_at`.

```
qr_scans_partitioned
├── qr_scans_2025_01  (janv 2025)
├── qr_scans_2025_02  (fev 2025)
├── ...
├── qr_scans_2026_04  (avr 2026) ← mois courant
└── qr_scans_default  (fallback)
```

**Partition pruning** : `WHERE scanned_at >= now() - interval '7 days'` ne scanne que la partition du mois courant (et éventuellement le mois précédent si on chevauche).

### 4.2 Vues matérialisées

**Problème** : Le dashboard exécute des agrégations coûteuses à chaque chargement.

**Solution** : Pré-calculer les stats dans des vues matérialisées, rafraîchies toutes les 15 minutes.

| Vue | Usage | Fraîcheur |
|-----|-------|-----------|
| `mv_daily_scan_stats` | Graphique temporel, stats par QR | 15 min |
| `mv_user_dashboard_stats` | 4 stat cards du dashboard | 15 min |
| `mv_top_countries` | Admin : top pays global | 15 min |

**Trade-off accepté** : données décalées de 15 min max. Pour les métriques temps réel (ex: "scans aujourd'hui"), on utilise une requête directe (rapide grâce au partitionnement).

### 4.3 Index partiels

```sql
-- Au lieu d'indexer TOUTE la colonne google_id :
CREATE INDEX idx_profiles_google_id ON profiles(google_id) WHERE google_id IS NOT NULL;
```

Index plus petit, plus rapide, car il exclut les lignes NULL (la majorité des users n'ont pas de google_id).

## 5. Maintenance automatisée

| Cron job | Fréquence | Fonction |
|----------|-----------|----------|
| Reset compteurs mensuels | 1er du mois | `reset_monthly_scan_counts()` |
| Expiration invitations | Quotidien | `cleanup_expired_invitations()` |
| Purge notifications | Hebdomadaire | `cleanup_old_notifications()` |
| Expiration clés API | Quotidien | `cleanup_revoked_api_keys()` |
| Refresh vues matérialisées | 15 min | `refresh_materialized_views()` |
| Création partitions futures | Mensuel | `ensure_future_partitions()` |

## 6. Évolution future

- **Read replicas** : séparer les lectures analytics (lourdes) des écritures (scans)
- **pg_partman** : automatiser la gestion des partitions (au lieu de la fonction custom)
- **TimescaleDB** : si le volume de scans dépasse les capacités du partitionnement natif
- **pg_cron** : remplacer les cron jobs externes par du scheduling interne PostgreSQL
