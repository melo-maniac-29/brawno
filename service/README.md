# Brawno's online service

Accounts, profiles, following and published plans, as a [Cloudflare Worker](https://developers.cloudflare.com/workers/)
in Rust with a [D1](https://developers.cloudflare.com/d1/) database. What it is for:
[the design](../docs/superpowers/specs/2026-12-29-people-design.md). The app works fully without it.

It has only ever run on a developer's computer. Nothing here needs a Cloudflare or Google account.

## Run and test it

You need Rust with `rustup target add wasm32-unknown-unknown`, and Node 22.19 or newer.

```sh
service/check
```

The first run installs what is missing inside `service/`: the pinned packages (`npm ci`) and `worker-build` in
`.tools/`, which on its first build also downloads `wasm-bindgen` and `wasm-opt` to your user cache. `./check` does
not call it, so that working on the app needs none of this.

To run a server on your computer, in `service/`:

```sh
export WRANGLER_SEND_METRICS=false
npx wrangler d1 migrations apply DB --local
npx wrangler dev                          # http://localhost:8787/v1/plans
```

Reading plans works like that. Signing in needs the id of a Google sign-in client, in `service/.dev.vars`
(not committed): `GOOGLE_CLIENT_IDS=….apps.googleusercontent.com`. Without one every sign-in is refused. There is no
way to turn the token check off: the tests make their own key and answer the Worker's request for Google's keys.

## The API

JSON under `/v1`. The types are in [`rust/api`](../rust/api/src/lib.rs), for the phone to use too. A signed-in request
sends `Authorization: Bearer <token>`. Every write by a signed-in account, except signing out and deleting the
account, sends a `Write-Id` made by the phone, and sending it again does nothing again. An error is
`{"error":{"code":"…","message":"…"}}`; decide what to show by `code`. Lists answer
`{"items":[…],"next":…}`, 20 at a time; send `next` back as `?cursor=`.

| | | Signed in |
|---|---|---|
| `POST /v1/sessions` | Sign in with a Google ID token; `born` (year and month) for a new account | |
| `DELETE /v1/sessions/current` | Sign out | yes |
| `DELETE /v1/sessions` | Sign out everywhere | yes |
| `GET /v1/me` | Your account | yes |
| `PUT /v1/me/profile` | Name, handle, line, town, links | yes |
| `DELETE /v1/me` | Delete the account and everything in it | yes |
| `GET /v1/me/following`, `/followers`, `/blocks`, `/plans` | Your lists | yes |
| `GET /v1/profiles/{handle}` | A public profile | no |
| `GET /v1/profiles/{handle}/plans` | Their listed plans | no |
| `PUT`, `DELETE /v1/follows/{account}` | Follow, unfollow | yes |
| `PUT`, `DELETE /v1/blocks/{account}` | Block, unblock | yes |
| `GET /v1/plans?place=&days=&q=` | Browse (most trained with first) or search (newest first) | no |
| `GET /v1/plans/{plan}` | One plan with its file | no |
| `PUT /v1/plans/{plan}` | Publish or change; the body is the plan file, the id is made by the phone | yes |
| `DELETE /v1/plans/{plan}` | Take down | yes |
| `POST /v1/plans/{plan}/use` | Be counted as training with it, `{"consent":true}` | yes |
| `POST /v1/reports` | Report a plan or a profile | yes |

## Rules worth knowing

- Every permission is decided in [`may`](src/may.rs).
- **Under 13** no account. **Under 18** no public profile, nobody follows them, they are left out of followers lists,
  and they publish no plan (a published plan shows its author).
- Stored about a person: the Google account id (no email address, no name from Google), the month from which they are
  adult, and what they typed into their profile.
- An author's first plan **waits** for a person. It opens by its link but is not listed. Three accounts reporting a
  plan **hide** it, and the author's next plan waits again.
- Fixed limits, beside the ones a minute in `wrangler.jsonc`: 50 plans an account (3 waiting), 2,000 follows and
  blocks, 20 reports a day. The limits a minute are approximate and counted in each Cloudflare location.

## The maintainer's command

`./review` lists what waits and what was reported, and approves, rejects or removes. It works on the local database;
`./review --remote` works on the real one. Run it without arguments for the commands.

## The database

Migrations are numbered files in `migrations/`. **Never edit one that has run on the real database**; add the next
number and add it to `migrations.sha256`. List queries are files in `src/queries/`, each checked by a test to use an
index; browsing is also measured with 100,000 plans (42 rows read a page, at any depth).

## What is known to be limited

- **Processor time.** The free plan allows 10 ms a request. Profiled locally on an Apple Silicon Mac, warm: publishing
  or opening a real plan about 3 ms; a 256 KB plan, the largest there can be, 6 to 8 ms; other requests 1 to 2 ms.
  Before the service around it existed, checking a 256 KB plan was also measured as the first request of a new process:
  9 to 11 ms, against 3 to 6 ms warm. Cloudflare's processors are not this Mac's, so **only a deployment can show whether
  the largest plans fit**. Cloudflare allows occasional overruns. If they do not fit: lower the size the service
  accepts (the largest plan that ships is 5 KB), or pay the $5 plan. Measure again with `node test/bench/service.mjs`.
- **Text search** reads about as many rows as there are newer matches before the page: 62 to 82 at the start of the
  list, but 99,000 deep in the list of a common word among 100,000 plans. The free plan has 5 million rows a day, so
  someone paging deep on purpose could use them up. Searching is limited to 30 a minute for each address.
- **Size.** A free D1 database holds 500 MB (not the 5 GB of the whole account): some 100,000 real plans, or about
  2,000 of the largest.
- D1 cannot export a database that has a full-text table; drop `plan_search` in a copy first.
- Deleted data stays in D1's point-in-time recovery for 7 days on the free plan. Say so in the privacy notice.

## Deploying, later

Needs the owner's accounts and has not been tried.

1. `npx wrangler login`, then `npx wrangler d1 create brawno`, and put the id it prints in `wrangler.jsonc` as
   `database_id` (keep that change out of the public repo).
2. Set `GOOGLE_CLIENT_IDS` in `wrangler.jsonc` to the app's sign-in client ids.
3. `npx wrangler d1 migrations apply DB --remote`, then `npx wrangler deploy` (it prints the startup time).
4. Publish a 256 KB plan and a normal one, and read their CPU time in the dashboard before anyone else uses it.
5. Give it a web address of our own before the app points to it, and publish a contact address.
