# Publishing LaunchPad Exchange

Nothing here deletes the Career Hub. It keeps its database, its Cloudflare Worker and its workers.dev address.

## Settings

| Name                                           | Where            | Secret? | What it is                                         |
| ---------------------------------------------- | ---------------- | ------- | -------------------------------------------------- |
| `CLOUDFLARE_API_TOKEN`                         | GitHub secret    | Yes     | Publishes to Cloudflare. Already set               |
| `PREVIEW_SUPABASE_URL`, `PREVIEW_SUPABASE_KEY` | GitHub variables | No      | Demonstration database address and publishable key |
| `PROD_SUPABASE_URL`, `PROD_SUPABASE_KEY`       | GitHub variables | No      | Live database address and publishable key          |
| `GOOGLE_SIGNIN`                                | GitHub variable  | No      | `true` once Google is set up in Supabase           |

The site never needs a service-role key.

## 1. A database (do this twice: demonstration, then live)

1. Create a new Supabase project. Never use the Career Hub project; the first migration refuses to run there.
2. Run the four files in `supabase/migrations/` in order.
3. In Authentication: site address and redirect addresses for the site, minimum password length 10. Live only: turn on "Confirm email" and connect an email sender (custom SMTP).
4. **Demonstration:** run `supabase/demo/seed.sql`, then sign in as the founder, load both curriculum packages under Modules, and run `select app.reset_demo();` so sample sessions use them.
   **Live:** register normally, then make yourself the first administrator:
   `insert into platform_admins (user_id) select id from auth.users where email = 'YOUR EMAIL';`
   Load both curriculum packages under Modules.

Make a package with `node scripts/package-curriculum.mjs <folder> <output.json> --after "practical test" --after "practical skills test"`.

## 2. Preview

Add the two `PREVIEW_` variables and push to `launchpad-exchange`, or run the Exchange workflow by hand. It publishes to `launchpad-exchange-preview` on workers.dev and tells search engines not to list it.

## 3. Production, still without the domain

Merging to `main` removes the Hub's automatic publishing, so the live Hub stays as it was. Then run the Exchange workflow on `main` with target `production`. It publishes to `launchpad-exchange` on workers.dev.

Before the domain moves:

- [ ] Hub database and storage backed up and the backup opened once
- [ ] No active paid Premium subscribers left in Stripe, or they have been told and refunded
- [ ] Terms, privacy notice, instructor agreement and data rules reviewed by a lawyer
- [ ] Password reset email arrives
- [ ] One full session booked, taught, reviewed and settled on the live database

## 4. Move launchpadeic.app

In Cloudflare: Workers, `launchpad-career-hub`, Settings, Domains, remove `launchpadeic.app`. Then `launchpad-exchange`, Settings, Domains, add `launchpadeic.app`. Add the domain to the Supabase redirect addresses first. Expect a short gap between the two steps.

**Undo:** do the same in reverse. No data moves in either direction.

Old Hub links such as `/roadmap` will show the "page not found" screen with a link home. The podcast sites have their own addresses and are not affected. The Hub's podcast bonus admin stays at its workers.dev address under `/admin/extras`.
