# Brawno's online service

Accounts, profiles, following, published plans and personal trainers, as a [Cloudflare Worker](https://developers.cloudflare.com/workers/)
in Rust with a [D1](https://developers.cloudflare.com/d1/) database. What it is for:
[the design](../docs/superpowers/specs/2026-12-29-people-design.md). The app works fully without it.

It is deployed, with sign-in still refused. Running and testing it here needs no Cloudflare or Google account.

## Run and test it

You need Rust with `rustup target add wasm32-unknown-unknown`, and Node 22.19 or newer.

```sh
service/check
```

With Flutter installed it also runs the app's own client against the service, through one whole story
(`test/online/story_test.dart`). The first run installs what is missing inside `service/`: the pinned packages (`npm ci`) and `worker-build` in
`.tools/`, which on its first build also downloads `wasm-bindgen` and `wasm-opt` to your user cache. `./check` does
not call it, so that working on the app needs none of this.

To run a server on your computer, in `service/`:

```sh
export WRANGLER_SEND_METRICS=false
npx wrangler d1 migrations apply DB --local
npx wrangler dev                          # http://localhost:8787/v1/plans
```

Reading plans works like that. Signing in needs the id of a Google sign-in client, in `service/.dev.vars`
(not committed): `GOOGLE_CLIENT_IDS=….apps.googleusercontent.com` and `SERVICE_KEY=` followed by 64 random hex
digits (`openssl rand -hex 32`). Without them every sign-in is refused. There is no
way to turn the token check off: the tests make their own key and answer the Worker's request for Google's keys.

## The app with it

```sh
flutter build apk --dart-define=BRAWNO_SERVICE=https://... --dart-define=BRAWNO_GOOGLE_CLIENT_ID=....apps.googleusercontent.com
```

The client id is the **web** client's, the same as in `GOOGLE_CLIENT_IDS`. Google also needs an Android client with the
app's package name and the signing key's SHA-1 in the same project. Without both settings the app has no online part
at all: no words about it, no requests and no Google library (`android/app/online.gradle`). Debug builds also accept
`http://` to this computer (`localhost`, or `10.0.2.2` from an emulator).

## The API

JSON under `/v1`. The types are in [`rust/api`](../rust/api/src/lib.rs), for the phone to use too. A signed-in request
sends `Authorization: Bearer <token>`. Every write by a signed-in account, except signing out and deleting the
account, sends a `Write-Id` made by the phone, and sending it again does nothing again. An error is
`{"error":{"code":"…","message":"…"}}`; decide what to show by `code`. Lists answer
`{"items":[…],"next":…}`, 20 at a time; send `next` back as `?cursor=`.

| | | Signed in |
|---|---|---|
| `POST /v1/nonces` | A nonce for Google sign-in (`setNonce`), good for one sign-in within 10 minutes | |
| `POST /v1/sessions` | Sign in with a Google ID token holding it; `born` (year and month) for a new account | |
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
| `GET /p/{plan}` | The page behind a shared link; it opens `brawno://plan/{plan}` in the app | no |
| `PUT /v1/plans/{plan}` | Publish or change; the body is the plan file, the id is made by the phone | yes |
| `DELETE /v1/plans/{plan}` | Take down | yes |
| `POST /v1/plans/{plan}/use` | Be counted as training with it, `{"consent":true}` | yes |
| `POST /v1/reports` | Report a plan or a profile | yes |

## Rules worth knowing

- Every permission is decided in [`may`](src/may.rs).
- **Under 13** no account. **Under 18** no profile is stored, nobody follows them, and they publish no plan (a
  published plan shows its author). Turning 18 makes nothing public until they save a profile.
- What is stored about a person, and what outlives deleting the account, is listed for the privacy notice in
  [the design](../docs/superpowers/specs/2026-12-29-people-design.md). `barred` holds an HMAC of the sign-in under
  `SERVICE_KEY`. **Changing that secret loses the bars already written**: they are no longer found. Each account takes
  up the new secret at its next sign-in, so later bars work from then on; a removal or deletion before that is written
  under the old one and is lost too.
- An author's first plan **waits** for a person. It opens by its link but is not listed. Three reports from accounts
  at least 7 days old **hide** a plan, and the author's next plan waits again. Every report reaches the maintainer. Once
  a version is approved or its reports dismissed, only reports about a later version can hide it.
- A changed plan replaces the file and its version number rises. The id of a plan that is gone is never used again.
- A block list keeps the name and handle only as they could be seen when blocking. A handle used for 7 days is held
  90 days for its former owner when given up; one used for less is free at once. One taken away by the maintainer is
  held however long it was used. Handles that pass for the app or its staff are refused.
- Fixed limits, beside the ones a minute in `wrangler.jsonc`: 200 writes an account a day and, apart from those,
  20 sign-ins (signing out and deleting the account are always possible, and starting again the same day resets
  neither). A used-up day answers `daily_limit` with `retry_at`; a write already done and sent again does not count.
  Also 50 plans an account (3 waiting), 2,000 follows and blocks, 20 reports a day and 3 handle changes a month. The
  limits a minute are approximate and counted in each Cloudflare location; an IPv6 /64 network counts as one address.
- A job runs daily (`triggers` in `wrangler.jsonc`) and removes what has run out.

## Personal trainers

Types: [`rust/api/src/coach.rs`](../rust/api/src/coach.rs). All need a session. A trainer names a client by account id.

| | | Who |
|---|---|---|
| `POST /v1/coach/invites` | A single-use code for 7 days, or with `to`, for one mutual follow | trainer |
| `GET /v1/coach/invites`, `DELETE /v1/coach/invites/{code}` | Open ones; take back or decline | trainer, or the one invited |
| `POST /v1/coach/preview` | Who a code is from, before accepting | client |
| `POST /v1/coach/accept` | Accept, saying what is shared | client |
| `GET /v1/coach` | Your trainer, invitations, and who may keep a copy | client |
| `PUT /v1/coach/sharing` | Earlier workouts, body weight, notes: on or off | client |
| `POST /v1/coach/sync` | Week, date changes, finished and removed workouts, weights, asks | client |
| `GET /v1/coach/training?since=` | The same without sending anything | client |
| `POST /v1/coach/end` | End it, `{"keep":true}` to let the trainer's phone keep its copy | client |
| `DELETE /v1/coach/kept/{trainer}` | Take that leave back | client |
| `GET /v1/clients?cursor=` | Clients, each with last trained and this week's days | trainer |
| `GET /v1/clients/{id}/training?since=` | Week, date changes, short history, weights | trainer |
| `GET /v1/clients/{id}/workouts?after=` | Workouts as they arrived, 50 at a time | trainer |
| `PUT /v1/clients/{id}/plan` | Give a week, change coming days | trainer |
| `DELETE /v1/clients/{id}` | End it | trainer |

- One trainer for each client, adults only, at most 200 clients a trainer. The list carries `active`, the number of
  clients.
- 2,000 items a person a day, beside the 200 writes: a workout, a removed workout, a body weight, a plan change and an
  ask are one item each, from the client and from the trainer. Ten years of workouts take two days. The count is kept
  under the keyed hash of the sign-in, so a new account gets no new one. `daily_limit` with `retry_at` says when to go
  on.
- What only takes away is never stopped by the day's limit: ending, sharing less, taking back leave to keep, and
  blocking. The limit per minute holds for them too.
- What a client shares is in a Durable Object of their own ([`coach_store`](src/coach_store.rs)); D1 has the relation
  and the list's summary. Ending, blocking or deleting either account stops reading at once. The object is emptied in
  the same request. If that fails, and after `./review remove-account`, a job every five minutes does it (20 objects a
  run), and tries a failing one again until it works.
- Cloudflare can restore a SQLite-backed object to any moment of the past 30 days, so what was deleted from one still
  exists in that recovery log for up to 30 days. The privacy notice says so.
- The object keeps body weight and notes only while they are shared, and workouts from before the first day only when
  asked for.

### What a phone must do

- Show in plain words what will be shared before `accept`, and send `from_ms`, the start of today.
- Send `relation` with every sync, plan change, change of sharing and end. `not_found` means it is not the one there is.
- After accepting, `sync` the week and coming date changes (`base` 0), then finished workouts: at most 50 and 256 KiB a
  request. With earlier ones, newest first, so that a day's limit never holds back today's.
- Keep `seq` for `since`, and each slot's `version` for `base`. Start both again when `relation` changes.
- Give every change its own `id`, and send the same one again after a failure. `lost` names those not applied, also
  one sent again so late that the service no longer remembers whether it has seen it.
- An ask carries the slot's `version`; an older one than the slot's is ignored.
- Send the same `date` for a workout each time, and `removed` when one is deleted.
- Show a slot the trainer wrote as changed when `value` differs from `was`; `was_as_week` means the week said it.
- A trainer's phone, having read every page of `clients`, erases what it holds of any relation in neither `items` nor
  `kept`, both of which run over all the pages. A `workout` of null erases that one.
- `not_found` on a sync means coaching has ended.

### What it costs on the free plan

| | Requests | D1 rows written | Object rows written |
|---|---|---|---|
| A finished workout | 1 + 1 to the object | 3 | 2 |
| Sent again | 1 + 1 | 1 | 0 |
| A plan change | 1 + 1 | 1 or 2 | 2, 3 once the history is full |
| Ten years of workouts (2,080), over two days | 42 + 42 | about 126 | about 4,160 |

A trainer with 30 clients training 4 times a week (17 workouts a day), if each client opens the app 3 times a day and the
trainer looks 10 times, comes to about 200 requests, 80 D1 rows written and 70 object rows written a day: each under
0.3% of the free 100,000. Requests run out first, at about 500 such trainers. Ten years take 3 MB of the 5 GB for
objects, and 4% of a day's object writes.

## The maintainer's command

`./review` lists what waits and what was reported, and approves, rejects or removes. It works on the local database;
`./review --remote` works on the real one. Run it without arguments for the commands.

## The database

Migrations are numbered files in `migrations/`. 0002 is the team workouts'. **`0001_first.sql` freezes at the first deployment**: until then it is
changed in place. **Never edit one that has run on the real database**; add the next number and add it to
`migrations.sha256`. List queries are files in `src/queries/`, each checked by a test to use an
index; browsing is also measured with 100,000 plans (42 rows read a page, at any depth).

## What is known to be limited

- **Processor time.** The free plan allows 10 ms a request. Profiled locally on an Apple Silicon Mac, warm: publishing
  or opening a real plan about 4 ms; a 256 KB plan, the largest there can be, 6 to 8 ms; other requests 1 to 2 ms.
  Before the service around it existed, checking a 256 KB plan was also measured as the first request of a new process:
  9 to 11 ms, against 3 to 6 ms warm. Cloudflare's processors are not this Mac's, so **only a deployment can show whether
  the largest plans fit**. Cloudflare allows occasional overruns. If they do not fit: lower the size the service
  accepts (the largest plan that ships is 5 KB), or pay the $5 plan. Measure again with `node test/bench/service.mjs`.
- **Text search** reads about 60 to 80 rows for a page of a common word among 100,000 plans, at the start of its list
  and deep in it. A word that most plans hold still costs the search index time. Searching is limited to 30 a minute for
  each address.
- **Deleting a very popular account** also deletes every follow and block of it and every count of its plans' use, in
  one go. With tens of thousands of followers that may write more rows than a free day allows.
- **Size.** A free D1 database holds 500 MB (not the 5 GB of the whole account): some 100,000 real plans, or about
  2,000 of the largest.
- D1 cannot export a database that has a full-text table; drop `plan_search` in a copy first.
- Deleted data stays in D1's point-in-time recovery for 7 days on the free plan, and in a Durable Object's for 30
  days. Say so in the privacy notice.

## Deploying, later

Needs the owner's accounts and has not been tried.

1. `npx wrangler login`, then `npx wrangler d1 create brawno`, and put the id it prints in `wrangler.jsonc` as
   `database_id` (keep that change out of the public repo).
2. Set `GOOGLE_CLIENT_IDS` in `wrangler.jsonc` to the app's sign-in client ids.
3. `openssl rand -hex 32 | npx wrangler secret put SERVICE_KEY`. Keep it: it is what recognises a barred sign-in.
4. `npx wrangler d1 migrations apply DB --remote`, then `npx wrangler deploy` (it prints the startup time).
   **Never deploy coaching before the team workouts.** Their objects are migration `v1` in `wrangler.jsonc` and
   coaching's `v2`, in one list in that order: a `v1` added after `v2` has run would not be applied. `./check` refuses
   the other order once both are in the tree.
5. Publish a 256 KB plan and a normal one, and read their CPU time in the dashboard before anyone else uses it.
6. Give it a web address of our own before the app points to it, and publish a contact address.
