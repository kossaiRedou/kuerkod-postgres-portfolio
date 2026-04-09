# kuerkod-postgres-portfolio

PostgreSQL database architecture for **Kuerkod** — a SaaS QR code platform built on Supabase.

This repository showcases advanced PostgreSQL skills through a real production schema:

- **16 tables** with full normalization, JSONB, CHECK constraints
- **50+ RLS policies** for multi-tenant row-level security
- **Partitioning** (RANGE by month on high-volume scan table)
- **Materialized views** for pre-computed dashboard analytics
- **PL/pgSQL functions** (triggers, cron jobs, RPC endpoints)
- **Full-text search** with pg_trgm (trigram similarity)
- **Versioned migrations** (V001→V003, transactional)
- **pgTAP tests** for RLS, triggers, and constraints
- **Monitoring queries** (slow queries, index efficiency, health checks)

See [docs/README.md](docs/README.md) for the full technical documentation with ERD diagram.

## Quick start

```bash
supabase start && supabase db reset
```

## Author

**Aibykalmaya**
