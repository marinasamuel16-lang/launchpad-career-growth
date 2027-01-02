# Publishing LaunchPad Marketplace

Nothing here deletes the Career Hub. It keeps its tables, its Cloudflare Worker and its workers.dev address.

## One Supabase project

Exchange lives inside the Career Hub's Supabase project (`launchpad-career-hub`), in areas of its own:

| Schemas                              | Holds                       | Who can use it                                                |
| ------------------------------------ | --------------------------- | ------------------------------------------------------------- |
| `public`                             | Career Hub and podcast data | The Hub and the podcast site. Exchange never touches it       |
| `exchange_demo`, `exchange_demo_app` | The fictional demonstration | The database role `exchange_demo_member`, which has only this |
| `exchange`, `exchange_app`           | Real customers, once live   | Signed-in members, under Exchange's own access rules          |

Accounts are the one shared part: an email address has one password across the Hub and the live Exchange.

`CLOUDFLARE_API_TOKEN` is the only secret, and GitHub already has it. The site never needs a service-role key. Set the GitHub variable `GOOGLE_SIGNIN` to `true` once Google sign-in is checked for the new address.

## 1. The demonstration

1. Back up first.
2. Run `supabase/install/demo.sql` as one transaction. It creates its schemas and fails if they already exist.
3. Add the schema to the ones the API serves (Supabase: Project Settings, Data API, Exposed schemas): `public, graphql_public, exchange_demo`. Keep the first two, because the Hub needs them.
4. Sign in as the founder, load both curriculum packages under Modules, then run `select exchange_demo_app.reset_demo();`. Then stop visitors from replacing the curriculum: `revoke execute on function exchange_demo.admin_import_curriculum(jsonb) from exchange_demo_member;` (grant it back to load a new version).

It resets itself every night. **Remove it:** take `exchange_demo` off the exposed schemas first, then
`select cron.unschedule('reset-exchange-demo'); drop schema exchange_demo, exchange_demo_app cascade;` and delete the accounts ending in `@demo.launchpad.example`.

**Update an installed demonstration** (loaded curriculum stays): run `supabase/install/demo-upgrade.sql` as one transaction. It only touches the two demonstration schemas. Run it before the matching site goes out, because the two change together.

After changing a migration or the seed, rebuild the file: `node scripts/build-sql.mjs demo > supabase/install/demo.sql`.

Make a package with `node scripts/package-curriculum.mjs <folder> <output.json>`.

## 2. Preview

Push to `launchpad-exchange`, or run the Exchange workflow by hand. It publishes to `launchpad-exchange-preview` on workers.dev and tells search engines not to list it.

## 3. Production, still without the domain

1. Run the output of `node scripts/build-sql.mjs live`, and expose the schema `exchange` as well.
2. People who already have a Hub account have no Exchange profile. Decide how they join before opening registration.
3. In Authentication: add the site's redirect addresses, minimum password length 10, "Confirm email" on, and an email sender (custom SMTP). These settings also apply to the Hub.
4. Register, then make yourself the first administrator:
   `insert into exchange.platform_admins (user_id) select id from auth.users where email = 'YOUR EMAIL';`
   Load both curriculum packages under Modules.
5. Merge to `main`. This removes the Hub's automatic publishing, so the live Hub stays as it was. Then run the Exchange workflow on `main` with target `production`. It publishes to `launchpad-exchange` on workers.dev.

For each company: settle its digital limits in the agreement and save them under Companies, Set limits. Credits cannot be added before that.

Before the domain moves:

- [ ] Hub database and storage backed up and the backup opened once
- [ ] The old Premium product turned off in Stripe
- [ ] Terms, privacy notice, instructor agreement and data rules reviewed by a lawyer
- [ ] Password reset email arrives
- [ ] A lawyer has checked how students solving a problem fits the rule that they do not do company work
- [ ] One full session booked, solved, closed and settled on the live database

## 4. Move launchpadeic.app

In Cloudflare: Workers, `launchpad-career-hub`, Settings, Domains, remove `launchpadeic.app`. Then `launchpad-exchange`, Settings, Domains, add `launchpadeic.app`. Add the domain to the Supabase redirect addresses first. Expect a short gap between the two steps.

**Undo:** do the same in reverse. No data moves in either direction.

Old Hub links such as `/roadmap` will show the "page not found" screen with a link home. The podcast sites have their own addresses and are not affected. The Hub's podcast bonus admin stays at its workers.dev address under `/admin/extras`.
