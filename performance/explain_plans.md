# EXPLAIN Plans — Analyse de performance des requetes critiques

Ce document presente les plans d'execution des requetes les plus frequentes
de Kuerkod, avec analyse et optimisations appliquees.

## 1. Listing QR codes d'un utilisateur (page principale)

```sql
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT id, title, content_type, short_url, scan_count, is_dynamic, created_at
FROM qr_codes
WHERE user_id = '550e8400-e29b-41d4-a716-446655440000'
ORDER BY created_at DESC
LIMIT 20;
```

### Plan attendu
```
Limit  (cost=0.42..15.30 rows=20)
  ->  Index Scan Backward using idx_qr_codes_user_created
        on qr_codes  (cost=0.42..450.00 rows=600)
        Index Cond: (user_id = '550e8400-...')
        Buffers: shared hit=5
```

### Analyse
- **Index utilise** : `idx_qr_codes_user_created (user_id, created_at DESC)`
- **Pas de Sort** : l'index couvre deja l'ordre DESC
- **Limit pushdown** : seules 20 lignes sont lues depuis l'index
- **Performance** : < 1ms meme avec 10 000 QR codes par user

---

## 2. Comptage des scans aujourd'hui (dashboard stat card)

```sql
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT count(*)
FROM qr_scans qs
JOIN qr_codes qc ON qc.id = qs.qr_code_id
WHERE qc.user_id = '550e8400-e29b-41d4-a716-446655440000'
  AND qs.scanned_at >= date_trunc('day', now());
```

### Plan attendu
```
Aggregate  (cost=150.00..150.01 rows=1)
  ->  Nested Loop  (cost=1.00..148.00 rows=50)
        ->  Index Scan using idx_qr_codes_user_created on qr_codes qc
              Index Cond: (user_id = '550e8400-...')
        ->  Index Scan using idx_qr_scans_qr_scanned on qr_scans qs
              Index Cond: (qr_code_id = qc.id AND scanned_at >= ...)
```

### Analyse
- **Nested Loop** efficace : d'abord les QR du user (index), puis les scans recents (index)
- **Partition pruning** : avec le partitionnement mensuel, seule la partition du mois courant est scannee
- **Performance** : < 5ms pour un utilisateur typique

---

## 3. Agregation scans par jour (graphique 7 jours)

```sql
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT
  qs.scanned_at::date AS date,
  count(*) AS scans
FROM qr_scans qs
WHERE qs.qr_code_id IN (
  SELECT id FROM qr_codes WHERE user_id = '550e8400-...'
)
AND qs.scanned_at >= now() - interval '7 days'
GROUP BY qs.scanned_at::date
ORDER BY date;
```

### Plan attendu (avec partitionnement)
```
Sort  (cost=200.00..200.05 rows=7)
  Sort Key: (scanned_at::date)
  ->  HashAggregate  (cost=180.00..195.00 rows=7)
        ->  Nested Loop Semi Join  (cost=1.00..170.00 rows=300)
              ->  Index Scan using idx_qr_scans_qr_scanned on qr_scans_2026_04 qs
                    Index Cond: (scanned_at >= ...)
              ->  Index Scan using qr_codes_pkey on qr_codes
                    Index Cond: (id = qs.qr_code_id)
                    Filter: (user_id = '550e8400-...')
```

### Analyse
- **Partition pruning** : ne scanne que `qr_scans_2026_04` (mois courant)
- **HashAggregate** : groupement en memoire (7 buckets seulement)
- **Alternative optimisee** : utiliser `mv_daily_scan_stats` pour eviter le calcul temps reel

---

## 4. Recherche full-text avec pg_trgm

```sql
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT id, title, similarity(title, 'marketing') AS score
FROM qr_codes
WHERE user_id = '550e8400-...'
  AND title % 'marketing'
ORDER BY score DESC
LIMIT 10;
```

### Plan attendu
```
Limit  (cost=50.00..50.02 rows=10)
  ->  Sort  (cost=50.00..52.00 rows=30)
        Sort Key: (similarity(title, 'marketing')) DESC
        ->  Bitmap Heap Scan on qr_codes
              Recheck Cond: (title % 'marketing')
              Filter: (user_id = '550e8400-...')
              ->  Bitmap Index Scan on idx_qr_codes_title_trgm
                    Index Cond: (title % 'marketing')
```

### Analyse
- **GIN index** `idx_qr_codes_title_trgm` : pre-filtre par similarite trigram
- **Bitmap scan** : efficace pour un nombre modere de resultats
- **Seuil de similarite** : `SET pg_trgm.similarity_threshold = 0.3` (defaut) pour controler la precision

---

## 5. Lookup short_url pour redirect (latence critique)

```sql
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT id, content, content_type, is_dynamic, is_active
FROM qr_codes
WHERE short_url = 'abc12345';
```

### Plan attendu
```
Index Scan using qr_codes_short_url_key on qr_codes
  Index Cond: (short_url = 'abc12345')
  Buffers: shared hit=3
```

### Analyse
- **Index UNIQUE** : lookup direct O(1) via B-tree
- **Performance** : < 0.1ms (critique pour la latence du redirect)
- **Cache** : les pages d'index sont quasi-toujours en shared_buffers

---

## Recommandations generales

| Aspect | Recommandation |
|--------|---------------|
| `shared_buffers` | 25% de la RAM disponible (min 256MB) |
| `work_mem` | 16-64MB pour les agregations analytics |
| `effective_cache_size` | 75% de la RAM totale |
| `random_page_cost` | 1.1 (SSD) au lieu de 4.0 (HDD par defaut) |
| `pg_trgm.similarity_threshold` | 0.3 (balance precision/rappel) |
| Vacuum | `autovacuum_vacuum_scale_factor = 0.05` sur qr_scans |
