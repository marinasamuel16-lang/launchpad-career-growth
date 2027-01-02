# LaunchPad Marketplace

The name people see lives in `src/lib/brand.ts` and `public/manifest.json`. Code, database, branch and preview address still say "exchange", the working name.

Expertise has no seniority. Companies buy learning credits, employees book live digital skills sessions with qualified students and early-career instructors, and professionals can choose to offer career conversations.

| Folder                                    | What it is                                                                 |
| ----------------------------------------- | -------------------------------------------------------------------------- |
| `src/`                                    | The site: TanStack Start, React, Tailwind, running on Cloudflare Workers   |
| `supabase/migrations/`                    | The database: tables, access rules, and every state change as a function   |
| `supabase/demo/seed.sql`                  | Fictional demonstration data. Resets itself nightly where `pg_cron` exists |
| `scripts/`                                | Package and load a curriculum                                              |
| `tests/`                                  | Database and browser tests                                                 |
| `supabase/hub-archive/`                   | The retired Career Hub's migrations, for reference. Never run them again   |
| `leader-drops-site/`, `live-guests-site/` | Podcast sites. They use the Career Hub tables and are not part of Exchange |

**This repository is public.** Never commit curriculum packages, answer keys, secret keys or business figures.

## Run it

```sh
bun install
cp .env.example .env.local   # fill in the two values
bun run dev
```

Tests need a throwaway local Supabase database (`supabase start` works) and refuse to run against a remote one.

```sh
TEST_SUPABASE_KEY=<anon key> TEST_DATABASE_URL=<postgres url> bun run test:db
psql "$TEST_DATABASE_URL" -f supabase/demo/seed.sql      # only where Exchange holds no real people
SITE_URL=http://127.0.0.1:4173 bun run test:browser      # also needs both curriculum packages loaded
```

Publishing and the domain switch: [docs/deployment.md](docs/deployment.md).
