# Brawno's online service

Accounts, profiles, following, published plans, workouts together ("team" in code; also planned for a day), personal
trainers and messages, as a
[Cloudflare Worker](https://developers.cloudflare.com/workers/) in Rust with a
[D1](https://developers.cloudflare.com/d1/) database and a
[Durable Object](https://developers.cloudflare.com/durable-objects/) for each team workout and for each client who
has a trainer. What it is for:
[what the app does with it](../docs/features.md#with-the-online-part). The app works fully without it.

What is deployed now is in [docs/status.md](../docs/status.md). Its address and ids are not in this repository, and
running and testing it needs no Cloudflare or Google account.

## Run and test it

You need Rust with `rustup target add wasm32-unknown-unknown`, and Node 22.19 or newer.

```sh
service/check
```

With Flutter installed it also runs the app's own client against the service, through three whole stories
(`test/online/story_test.dart`, `coach_story_test.dart` and `test/team/story_test.dart`). The first run installs what is missing inside `service/`: the pinned packages (`npm ci`) and `worker-build` in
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
`http://` to this computer (`localhost`, or `10.0.2.2` from an emulator). Messages need
[four settings more](../docs/releasing.md#set-up-messages-through-google-once).

## The API

JSON under `/v1`. The types are in [`rust/api`](../rust/api/src/lib.rs), for the phone to use too. A signed-in request
sends `Authorization: Bearer <token>`. Every write by a signed-in account, except signing out and deleting the
account, sends a `Write-Id` made by the phone, and sending it again does nothing again. An error is
`{"error":{"code":"…","message":"…"}}`; decide what to show by `code`. Lists answer
`{"items":[…],"next":…}`, 20 at a time; send `next` back as `?cursor=`.

| | | Signed in |
|---|---|---|
| `POST /v1/nonces` | A nonce for Google sign-in (`setNonce`), good for one sign-in within 10 minutes | |
| `POST /v1/sessions` | Sign in with a Google ID token holding it; `born` (year and month) for a new account; the app sends December where the year alone decides | |
| `DELETE /v1/sessions/current` | Sign out | yes |
| `DELETE /v1/sessions` | Sign out everywhere | yes |
| `POST /v1/me/opened` | ["I opened the app"](#how-many-use-it), once a week. Answers `{"adult":…}`. No `Write-Id` | yes |
| `GET /v1/me` | Your account | yes |
| `PUT /v1/me/profile` | Name, handle, line, town, links, [avatar](#the-profile) | yes |
| `GET`, `PUT /v1/me/shown` | [What your profile shows](#the-profile) | yes |
| `DELETE /v1/me` | Delete the account and everything in it | yes |
| `GET /v1/me/following`, `/followers`, `/blocks`, `/plans` | Your lists | yes |
| `GET /v1/me/friends` | Those you follow who follow you back, each with the `week` they show to friends | yes |
| `GET /v1/me/counts` | `following`, `followers` (counted to 1001 at most) and `blocked` | yes |
| `DELETE /v1/followers/{account}` | They no longer follow you. They are not told, and may follow again | yes |
| `GET /v1/profiles/{handle}` | A public profile | no |
| `GET /v1/profiles/{handle}/plans` | Their listed plans | no |
| `PUT`, `DELETE /v1/follows/{account}` | Follow, unfollow. With `{"code"}`, that account's friend code, both follow each other at once | yes |
| `POST /v1/me/friend-code` | A `code` to show someone, and `until` when it works (ten minutes). 18 or older, with a profile | yes |
| `PUT`, `DELETE /v1/blocks/{account}` | Block, unblock | yes |
| `GET /v1/plans?place=&days=&q=` | Browse (most trained with first) or search (newest first) | no |
| `GET /v1/plans/{plan}` | One plan with its file | no |
| `GET /p/{plan}` | The page behind a shared link; it opens `brawno://plan/{plan}` in the app | no |
| `GET /t/{code}` | The page behind an invite link; it opens `brawno://join/{code}` | no |
| `PUT /v1/plans/{plan}` | Publish or change; the body is the plan file, the id is made by the phone | yes |
| `DELETE /v1/plans/{plan}` | Take down | yes |
| `POST /v1/plans/{plan}/use` | Be counted as training with it, `{"consent":true}` | yes |
| `POST /v1/reports` | Report a plan or a profile | yes |
| `POST /v1/teams` | Start a team workout; the body is a plan file with one routine, up to 16 KB | yes |
| `POST /v1/teams/look` | Who hosts and what is trained, before accepting; same body and refusals as joining | yes |
| `POST /v1/teams/join` | Join with `{"code":…}`, or accept an invitation with `{"team":…}` | yes |
| `GET /v1/me/team` | The one you are in, or `{"team":null}` | yes |
| `GET /v1/me/invites` | Invitations to you | yes |
| `DELETE /v1/me/invites/{team}` | Decline | yes |
| `PUT /v1/teams/{team}/invites/{account}` | Invite someone you follow who follows you (host) | yes |
| `DELETE /v1/teams/{team}/members/{account}` | Leave (your own id), or remove someone (host) | yes |
| `DELETE /v1/teams/{team}` | End it for everyone (host) | yes |
| `GET /v1/teams/{team}/socket` | The web socket of the session | yes |

## The profile

The types are in [`rust/api/src/lib.rs`](../rust/api/src/lib.rs) and [`shown.rs`](../rust/api/src/shown.rs).

**Avatar.** `a1` and eleven small letters, such as `a1bfkaaacbdaa`. In `PUT /v1/me/profile`, leaving `avatar` out
keeps the one there is (older apps do not know it) and `""` takes it away. It comes back in `GET /v1/me`, a
profile, and each person of the lists (following, followers, friends, blocked), invitations and coaching, left out
when there is none.

**What is shown** is three parts, each with `"for"`: `nobody` (at first), `friends` or `anyone`; the week never
`anyone`. And `may_name`. `PUT /v1/me/shown` is at most 1 KB. A part that is sent replaces the stored one; **one left
out stays as it is** (so an app that does not know a later part never deletes it). The app sends the parts chosen, and
weekly the parts shown, with their numbers. **What only takes away goes alone**, as `{"n":…, "week":{"for":"nobody"}}`, the narrower `for`
or `"may_name":false`, with nothing else in it that could have it refused; a part shown more narrowly is so without
its numbers until the app sends them anew. `"for": "nobody"` has no `data` and deletes what was stored of that part. A part may be `friends` or `anyone`
without `data`, while there is nothing to show yet. No `Write-Id` is needed: sending it again shows nothing else.

```json
PUT /v1/me/shown
{
  "n": 4,
  "year": { "for": "anyone", "data": { "weeks": "------------------------------0123012301230123012301", "to": "2026-12-21" } },
  "lift": { "for": "friends", "data": { "exercise": "barbell-squat", "reps": 5, "from": "2026-10", "weights": [60000, null, 72500] } },
  "week": { "for": "friends", "data": { "of": "2026-12-28", "days": [{ "name": "Legs and glutes", "done": 1 }, null, null, { "name": "Back", "done": 0 }, null, null, null] } },
  "may_name": true
}
```

The answer is what is stored now, with every part, and so is `GET /v1/me/shown` (before the first `PUT`:
`{"n":0,"year":{"for":"nobody"},"lift":{"for":"nobody"},"week":{"for":"nobody"},"may_name":false}`). Names of days
come back with the spaces around them cut off.

- **`n` is the last answer's `n` plus one, never a time**, and at most 1,000,000,000 or, past that, the stored one plus one, so that
  nobody is ever locked out of `nobody`. A request whose `n` is above
  the stored one is done as sent. Any other can only take away (a narrower `for`, `may_name` off), never widen or
  replace, and the stored `n` then goes above both, so that what another phone sends without having seen this is
  refused in turn. A request that says `nobody` or `may_name` false raises `n` also where that was so already. On
  a used-up day such a one, late and with nothing to take, is answered with what is stored.
- **After a sign-in**, where something is shown already, the app sends no numbers from that phone until the person
  has said once that its training may be shown. Taking away needs no yes.
- **What waits on the phone** is one record for each account: the last answer, and at most one choice for each part
  and for `may_name` that has not arrived. What takes away goes first, alone, as `n` one above the last answer's,
  without asking. Before anything that gives, the app does `GET`, and it goes only if the state is the one the choice
  was made on, or that with what this phone has sent since (its answer lost), `n` then one step further at most, and
  no fewer see that part than before. Otherwise the choice is dropped and the person told. What takes away outlives a
  sign-in that the service ends, for the same account alone.
- **The app** takes the answer's state as its own. If it differs from what was sent, it sends again only when the
  person chooses again. After a sign-in, also on a new or reinstalled phone, it does `GET` before its first `PUT`
  (but one that only takes away) and takes what is there; it never sends its own defaults. A send with no new choice (the weekly one) does `GET`
  first too, so that it does not take away what was turned on from another phone.
- **`null` is refused** for a part and for `may_name`: it does not delete and it is not "left out". Only
  `{"for":"nobody"}` deletes.
- **Later:** a fourth part needs a "Nobody for everything" that an older app can send too. Today an older app
  cannot take away a part it does not know, and it leaves it out, so it stays as it was.
- **Weeks that are over.** `year.to` is the Monday of a week that has ended, and `lift` reaches no later than this
  month: the app puts in it only what was done in weeks that are over.
- **Limits.** `weeks` is 52 characters, `-` only at the start; `weights` 1 to 12 grams with a first and a last;
  `exercise` one of the catalogue that is done with reps; `days` exactly seven; a day's `name` at most 60 bytes of UTF-8 as it
  is written in JSON, so `"` and `\` count two (60 Latin letters, 20 Malayalam ones; cut between letters). With
  that, every allowed request fits in 1 KB, written without spaces.
- A change counts as one of the day's writes. What takes away is never stopped by the limit.
- Under 18: `adults_only`. Without a saved name: `name_needed`.

**Seeing it.** `GET /v1/profiles/{handle}` gives `year`, `lift` and `week` as the `data` above, each only if the one
asking may see it. There is no `for` there and no sign of a part that is hidden.

```json
GET /v1/profiles/meera
{ "id": "…", "handle": "meera", "name": "Meera", "line": "", "town": "", "links": [], "avatar": "a1bfkaaacbdaa",
  "follows": true, "follows_me": true,
  "year": { "weeks": "…", "to": "2026-12-21" }, "week": { "of": "2026-12-28", "days": ["…"] } }
```

| Who asks | Sees a part for `friends` | for `anyone` |
|---|---|---|
| The person | yes | yes |
| A friend: each follows the other, both 18 or older | yes | yes |
| Another signed-in adult, also a follower or one followed | no | yes |
| Under 18, or signed out | no | no |
| Either has blocked the other | `not_found`, the whole profile | `not_found` |

**Friends in one step.** A profile's link is public, so following by it only asks: the other has to follow back. A
friend code is what one person shows another on purpose. It is `expiry.mac`, the mac over the account and the expiry
with `SERVICE_KEY`, and is stored nowhere. Whoever sends it with their follow within ten minutes is followed back in
the same write, if the one who showed it could have followed them: both 18 or older, both with a profile, no block
either way, the limit of 2,000 not reached. A code that is wrong, old or another account's makes a plain follow, and
the answer is the same.

A part out of date is left out: the week 8 days after its Monday, the year 52 weeks after `to`, the exercise 12
months after its last month.

**How long it is kept.** Until it is replaced, chosen `nobody` (which reaches the service when the phone is next
connected), or the account is deleted. A part out of date is read out to nobody else, and the daily job deletes its
data, keeping who was to see it. Blocking and unfollowing change who sees it as soon as they reach the service.
Signing out, also everywhere, keeps it, like the profile. No time of day is stored with it.

**What can still be learned.** The week changes as its owner trains, so a friend who looks often can tell when a
workout was done. The year and the exercise are sent the first time the app is opened after a week has ended, so one
who looks daily can tell which day that was.

### What it costs on the free plan

Rows as D1 counts them (`test/profile_cost.test.mjs`, among 1,000 other accounts), with the session's two:

| | Rows read | Rows written |
|---|---|---|
| Open a profile (one query, also when nothing may be seen) | 6 | 0 |
| `GET` what is shown | 4 | 0 |
| `PUT` what is shown | 11 | 2 |
| The daily job, for what is out of date | 1 for each person who has ever shown something | 1 for each one with something out of date |

The free plan's 100,000 rows written a day are some 50,000 sends, and its 5 million rows read are some 800,000 profile
openings, so the 100,000 requests a day run out first. The app sends when a week has ended and when "My week"
changes: a few times a week for each person who shows something. The list of friends reads one row more for each
friend who shows something.

Counts read the account's row and one index row for each follower, 1001 at most: some 5,000 openings of People a day
for an account with that many, within the free 5 million. Neither counting nor removing a follower needed a migration.

## Team workouts

The messages are in [`rust/api/src/team.rs`](../rust/api/src/team.rs). The phone opens the socket with its
`Authorization` header (never a token in the address), says `{"type":"hello","v":1}` and gets `welcome`: the routine
and everyone's state. After that it sends its whole state as `update` with a number `n` that only grows; the object
keeps the newest and passes it on. A repeat or an older one does nothing, so after a lost connection the phone just
connects again, and sends its state if the `n` in its own entry of `welcome` is behind. Hidden weights are dropped on
arrival. No free text passes through, except the names on profiles and the routine the host started with.

Each member comes with `here` and with `at`, when their phone last said something. Phones close their socket when out
of view, so the app says "away" only after 5 minutes without contact, and not before a rest is a minute over.

- The host starts it, gets an 8 character code and a link to it (`/t/<code>`), and may invite. At most 8 people,
  one session at a time for each account, adults with a saved name only. It ends when the host ends it, when the last
  member leaves, or after 6 hours.
- **Under 18: none.** An invitation needs two who follow each other, and nobody can follow someone under 18.
- A wrong code, a full session, a removal and a block all answer `not_found`. Looking answers so only for the
  host's blocks and one's own; a block by another member shows when joining is refused, which cannot be helped, as the
  two must not meet. A day allows 10 sessions started and
  40 tries at getting into one (looking or joining, by code or invitation, planned ones too); deleting the account and coming back does
  not start these again.
- Blocking someone in your session: the host's block removes them, anyone else's takes the blocker out.
- Each socket: messages up to 16 KB, text only, 60 in 10 seconds, and one `hello`. Each member: 600 updates and 20
  cheers a session, leaving and coming back included. Hiding one's weights still works once the updates are used up.
  Over the first three the socket is closed (1009, 1003, 1008); 4000 means another connection of yours took its
  place, 4001 that you are no longer in the session, 1000 after `ended` that it is over.
- The object hibernates between messages (`ping` is answered without waking it). D1 holds only who may be there
  (`migrations/0002_teams.sql`), and is what counts: leaving is written there first, the object asks it again before
  it lets a socket in, and every 10 minutes its alarm takes out whoever is no longer there (a removal by the
  maintainer, an account deleted while the object failed). The alarm removes everything when the time is up, whatever
  the database does; the daily job tells the objects of sessions that are over to do so, 20 a run, and removes the
  rows.
- `0002_teams.sql` applies over a database that already holds `0001` and rows
  ([`test/migrate.test.mjs`](test/migrate.test.mjs)). Apply it before deploying this Worker.

### What the free plan holds

[Durable Objects](https://developers.cloudflare.com/durable-objects/platform/pricing/), checked 2026-12-29. For an
hour of four people, allowing 70 messages each (a set is one; 280 in all):

| Free each day | An hour of four uses | Hours it allows |
|---|---|---|
| 100,000 rows written | about 310 (one a message, a few to start, join and end, 6 for the alarm) | **about 320** |
| 100,000 object requests | 43 (messages count 20 to 1, 20 connections, 3 joins, 6 alarms) | about 2,300; about 310 if each message counted whole |
| 13,000 GB-s | under 1, hibernating (6 s awake at 128 MB) | over 10,000; 28 if it never slept |
| 100,000 Worker requests, shared with the whole API | about 30, up to 150 where phones are often out of view (each return connects again) | about 700 to 3,300 |
| 5 million rows read | about 1,000 | about 5,000 |

So about **320 hours of four-person workouts a day**, or 1,280 hours of one person's training in a team. The check
every 10 minutes costs a session 6 object requests, 6 rows written and at most 48 rows read in D1 an hour, also when
nobody is connected. Rows written
run out first. Worked out from the price list, not measured on Cloudflare. Past a free limit, team workouts fail
until 00:00 UTC, and everyone's own logging goes on.

## Planned workouts

A team workout with a day: "meet" in code, never on a screen. Types: [`rust/api/src/meet.rs`](../rust/api/src/meet.rs).
All need a session, an adult and a saved name; writes need a `Write-Id` (not `look`).

| | |
|---|---|
| `GET /v1/me/inbox` | Those you host or are asked to that are not over, and the service's clock. Empty under 18 |
| `PUT /v1/meets/{id}` | Make (the phone makes the id) or change: workout, dates, who to ask and whom to take out |
| `GET /v1/meets/{id}` | One, with its plan file. For who is asked, `new` becomes `seen` |
| `POST /v1/meets/look` | One by its code, before answering |
| `PUT /v1/meets/{id}/answer` | `yes` or `no` for a version, the first time also by code; with `start`, one date of a weekly one |
| `DELETE /v1/meets/{id}` | The host cancels it; `?start=` takes out one date |
| `POST /v1/meets/{id}/start` | From 24 hours before a date to 6 hours after: start its team workout or join it |

- **Who.** By name, only friends: each follows the other, both 18 or older. By its 9-letter code, whoever holds it,
  while there is room for them: 8 people with the host.
- **One answer for every refusal.** Blocked, full, over, cancelled, never there and not yours are all `not_found`.
  Under 18 is `adults_only`, without a name `name_needed`.
- **A new day or time** raises `version` and asks everybody again; an answer or change for an older one is refused
  with `changed`. A changed workout or a date taken out raises only `plan_version`, and answers stay; a change says
  both. Of two changes at once the second does nothing. Later dates of a weekly one are not a change, and a date
  about to be is kept though a phone with a fast clock leaves it out.
- **Who has started** comes with each one as `started`: a date and an account, for those still in its team workout. No
  other request is made for it.
- **One date of a weekly one** is moved with `moving`, the moment it had: `starts` has it at its new time. Nobody is
  asked again, `plan_version` grows, and who skipped it skips the new time. Neither the old nor the new time may be
  the last date or after it, so that later dates are still counted from the usual time.
- **Twice or late.** A `Write-Id` seen before does nothing. Making one that exists changes nothing. A cancelled one
  stays cancelled.
- **Blocking, unfollowing or removing a follower**, either way, takes each out of what the other planned, at once. A block also reaches
  the session a planned workout started. Two guests who block each other do not see each other in the list, and only
  the first of them gets into the session. Whoever is taken out, the code is a new one.
- **A first "no" by code** is answered 204 and adds nobody.
- **Starting** is `POST /v1/teams` again, with the planned workout's host as the session's, also when a guest starts
  it. Who comes second gets into the same session, also in the same moment (`meet_starts`). It counts against the
  starter's 10 a day.
- **Limits.** 20 open ones a host, 8 dates each, none more than a year ahead, a plan of 16 KB with one workout,
  checked as a team's is. `look`, and an answer by code, count with the 40 tries a day at team codes.
- **Kept** until the day after its last date (the daily job). A cancelled one keeps no plan and nobody's name, except
  the plan while a report about its host is open, 30 days at most.
- **Asking.** The app asks `GET /v1/me/inbox` when it is opened, at most every 15 minutes, after its own changes and
  when a [message](#messages-through-google) arrives. One that was there and is gone, with dates still to come, was cancelled (unless `more` is true). It gives
  40 at most and counts against an account's requests a minute.
- Names typed into one are the host's: they can be reported as a profile is. `./review meets <account>` shows them
  and `clear-profile` takes them away.
- `0005_meets.sql` only adds tables. Apply it before deploying this Worker.

### What it costs on the free plan

D1 rows, measured on the local database with the Worker as deployed, triggers and indexes counted
([`test/meet_cost.test.mjs`](test/meet_cost.test.mjs)). Each is one Worker request.

| | Read | Written |
|---|---|---|
| Ask two friends | 31 | 11 |
| The inbox, with nothing / with one of three | 3 / 11 | 0 |
| Open one | 15 | 1 |
| Answer | 31 | 4 |
| Look by code | 9 | 1 |
| Start / join | 13 / 25 | 11 / 5 |
| Change the time / cancel | 43 / 13 | 9 / 6 |

The daily job reads each planned workout once, to take the workout out of cancelled ones.

A day of **1,000 people**, each in one planned workout of three and each opening the app 4 times (333 workouts, the
inbox 4,000 times): about **6,000 Worker requests** (6% of the free 100,000), **100,000 rows read** (2% of 5 million)
and **18,000 rows written** (18% of 100,000), the tidying up included. **The live session is what runs out first:**
333 workouts of an hour for three write about 80,000 of the 100,000 object rows a day
([above](#what-the-free-plan-holds)), so about 1,200 such people a day fit on the free plan, if all of them train
together every day.

## What it costs, and how to see it

Measured on a local database of 10,000 accounts and 100,000 plans (`node test/bench/cost.mjs`, after `service/check`,
also lists every query that reads a whole table: only the daily job and two tiny ones do). Prices and limits checked
2026-12-31: [Workers](https://developers.cloudflare.com/workers/platform/pricing/),
[D1](https://developers.cloudflare.com/d1/platform/pricing/),
[Durable Objects](https://developers.cloudflare.com/durable-objects/platform/pricing/).

In an hour of training with the phone out of view 30 times, the app makes about 14 requests, or 34 with a trainer.

It asks who one is, and what a trainer sent, at most every 5 minutes on coming back. What waits to be sent goes
at once, and nothing is cached anywhere, so blocking, "Nobody" and deleting take effect as before.

**How many people a day.** An estimate, taking a signed-in person to train an hour and look at People twice: about 25
requests, 400 rows read and 5 rows written.

| | Free | $5 a month |
|---|---|---|
| Requests | **about 4,000 people a day** (100,000 a day) | 10 million a month included, about 13,000 people a day; then $0.30 a million |
| D1 rows read / written | about 12,000 / 20,000 people | 25 billion / 50 million a month included |
| Team workouts, an hour of four | **about 320 a day** (100,000 object rows written) | about 5,000 a day included |

On the free plan requests run out first, and with everyone training in groups of four every day, the team workouts
do, at about 1,300 people. On the paid plan nothing stops: what is over is billed.

**When the free day is used up,** requests fail until 00:00 UTC. The app goes on without internet and keeps what
waits to be sent: the database and the objects say `daily_limit`, and Cloudflare's own error 1027 is read the same
way, so no phone keeps asking or gives a change up.

**Seeing it,** in the Cloudflare dashboard, each with a graph by day: Workers & Pages > the Worker > Metrics
(requests, errors, processor time), Storage & Databases > D1 > the database > Metrics (rows read and written),
and Durable Objects > Metrics (requests, rows, duration). There is no early warning built in: look once a week, and
when something nears half of a free limit, lower the limits in `wrangler.jsonc` or move to the paid plan.

**Off switches.** An empty `GOOGLE_CLIENT_IDS` stops every new sign-in, and with it every new person: the app asks for one before its first use. Turning the Worker's route off in the
dashboard (Settings > Domains & Routes) stops everything; the app carries on without it.

## How many use it

Two numbers for each week, and nothing else: accounts made, and accounts that came (signed in, or said `POST
/v1/me/opened`). An account keeps the week it last came in `seen_week`, and a change of it adds one to that week in
the table `weekly` (migration 0007, two triggers), so the numbers stay when an account is deleted. No day, no time,
nothing about training. `./review --remote numbers` prints them.

The app sends the request once a week, and it also keeps a session that is in use from running out. It costs one
request, 2 rows read and 2 written a person a week (one more written every second month or so), and for someone
with no profile it is all the app asks. "Opened" means opened with internet: the numbers are a floor. Builds made
from the public source without our settings are not in them.

## Messages through Google

[`src/push.rs`](src/push.rs), types in [`rust/api/src/push.rs`](../rust/api/src/push.rs). Firebase Cloud Messaging
(HTTP v1), only with the secret `FCM_SERVICE_ACCOUNT` (a service account's JSON key,
[setup](../docs/releasing.md#set-up-messages-through-google-once)). Without it no address is kept and nothing is sent.

| | | Signed in |
|---|---|---|
| `PUT /v1/me/push/{address}` | This phone's Firebase installation id, with `{"kinds":[…]}` (all if left out). Under 18 nothing is kept. 204 | yes |
| `DELETE /v1/me/push/{address}` | No more to this phone | yes |

- A message is `{"kind":"asked"}` and nothing else: `asked`, `answered`, `changed`, `cancelled`, `started`,
  `trainer`. High priority, kept by Google for a day (`started` for 3 hours).
- Sent after the answer has gone (`waitUntil`). A failure is logged and changes nothing about the request.
- At most 5 phones an account and 20 messages a day to each account. One request sends at most 36 outside requests
  (7 people with 5 phones, and Google's token), under the free plan's 50.
- Nobody with a block either way is told. `trainer` at most once in 10 minutes for a client.
- An address goes with its sign-in, after 60 days unused (the daily job), with the account, and when Google says it
  is gone.
- `0006_push.sql` adds a table and three columns. Apply it before deploying this Worker.

## Rules worth knowing

- Every permission is decided in [`may`](src/may.rs).
- **Under 16** no account. **Under 18** no profile is stored, nobody follows them, and they publish no plan (a
  published plan shows its author). Turning 18 makes nothing public until they save a profile.
- What is stored about a person, and what outlives deleting the account, is in [PRIVACY.md](../PRIVACY.md). `barred` holds an HMAC of the sign-in under
  `SERVICE_KEY`. **Changing that secret loses the bars already written**: they are no longer found. Each account takes
  up the new secret at its next sign-in, so later bars work from then on; a removal or deletion before that is written
  under the old one and is lost too.
- An author's first plan **waits** for a person. It opens by its link but is not listed. Three reports from accounts
  at least 7 days old **hide** a plan, and the author's next plan waits again. Every report reaches the maintainer. Once
  a version is approved or its reports dismissed, only reports about a later version can hide it.
- A changed plan replaces the file and its version number rises. The id of a plan that is gone is never used again.
- A block list keeps the name, handle and avatar only as they could be seen when blocking. A handle used for 7 days is held
  90 days for its former owner when given up; one used for less is free at once. One taken away by the maintainer is
  held however long it was used. Handles that pass for the app or its staff are refused.
- Fixed limits, beside the ones a minute in `wrangler.jsonc`: 200 writes an account a day and, apart from those,
  20 sign-ins (a minute, one address may sign in 60 times: a gym's network is one address for everyone on it; signing out and deleting the account are always possible, and starting again the same day resets
  neither). A used-up day answers `daily_limit` with `retry_at`; a write already done and sent again does not count.
  `PUT /v1/me/shown` keeps no `Write-Id`: a late request with nothing to take away writes and counts nothing, and
  what takes away is done also on a used-up day.
  Neither does a `DELETE` (leaving, ending, removing, declining, unfollowing, unblocking, taking a plan down), which
  is noted only when it removes something. Blocking counts, as any id can be blocked.
  Also 50 plans an account (3 waiting), 2,000 follows and blocks, 20 reports a day and 3 handle changes a month. The
  limits a minute are approximate and counted in each Cloudflare location; an IPv6 /64 network counts as one address.
- A job runs daily (`triggers` in `wrangler.jsonc`) and removes what has run out.
- A maintainer's `remove-account` reaches an open socket within 10 minutes.

## Personal trainers

Types: [`rust/api/src/coach.rs`](../rust/api/src/coach.rs). All need a session. A trainer names a client by account id.

| | | Who |
|---|---|---|
| `POST /v1/coach/invites` | A single-use code for 7 days, or with `to`, for one mutual follow | trainer |
| `GET /v1/coach/invites`, `DELETE /v1/coach/invites/{code}` | Open ones; take back or decline | trainer, or the one invited |
| `POST /v1/coach/preview` | Who a code is from, before accepting | client |
| `POST /v1/coach/accept` | Accept, saying what is shared | client |
| `GET /v1/coach` | Your trainer and invitations | client |
| `PUT /v1/coach/sharing` | Earlier workouts, body weight, notes: on or off | client |
| `POST /v1/coach/sync` | Week, date changes, finished and removed workouts, weights, asks | client |
| `GET /v1/coach/training?since=` | The same without sending anything | client |
| `POST /v1/coach/end` | End it | client |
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
- What only takes away is never stopped by the day's limit: ending, sharing less and
  blocking. The limit per minute holds for them too.
- What a client shares is in a Durable Object of their own ([`coach_store`](src/coach_store.rs)); D1 has the relation
  and the list's summary. Ending, blocking or deleting either account stops reading at once. The object is emptied in
  the same request. If that fails, and after `./review remove-account`, a job every five minutes does it (20 objects a
  run), and tries a failing one again until it works.
- On the free plan, writes a day are limited. With those of the objects used up, ending still stops reading at once,
  but the object is emptied only after 00:00 UTC. With those of D1 used up, ending itself fails until 00:00 UTC and the
  trainer can read until then; the app never gives an end up, and sends it when it is next open.
- Cloudflare can restore a SQLite-backed object to any moment of the past 30 days, so what was deleted from one still
  exists in that recovery log for up to 30 days. The privacy notice says so.
- The object keeps body weight and notes only while they are shared, and workouts from before the first day only when
  asked for. Body weight from before the first day is never kept or given, whatever an app sends.
- The list's summary of a client has `planned` and `done`, bit 0 Monday, and `asks`: bit 7 when the client asks for
  something back, the others the days it is about. A day is not planned if its plan was changed after it and it was not
  done, so a day counts only when the client could have known of it.

Each line of a note on a planned exercise is one more item, at most 300 a request. The store keeps a mark for at most
2,000 lines of each side; a line it cannot mark is not kept.

### The most one account can make it write

In one day, by rows written. Whatever a request holds is counted: at most 200 writes and 2,000 items.

| What is sent | Object rows for one item | For 2,000 items |
|---|---|---|
| A finished or removed workout (the row and its index) | 2 | 4,000 |
| A body weight (with the oldest dropped) | 2 | 4,000 |
| A deleted body weight, or a line of a note | 1 | 2,000 |
| A plan change (history, its trimming, the mark of it, the slot) | 4, one more for a new date | 10,000 |
| Asking for a change back, or taking that back | 5 | 10,000 |

So items write at most 10,000 object rows, a tenth of the free 100,000. The 200 requests add at most 400 (the week
and what the phone has). Sharing less or ending rewrites or deletes what is stored, once: what was stored that same day
at most doubles the figure to 20,000, and what was stored before costs once the rows it cost to write. Ten years of
workouts are about 4,000. D1 gets at most about 3,000 rows: 10 for a write such as accepting, 3 for a sync (the day's
two counts and the list's summary).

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
- A trainer's phone, having read every page of `clients`, erases what it holds of any relation not in `items`, over all
  the pages. A `workout` of null erases that one.
- Send `sent_ms`, when the request was composed. A workout or removal older than what the store has changes nothing,
  so a late request cannot undo a newer one; a time past the service's is taken as the service's.
- Every answer to `sync` and `training` has `now`, the service's time. A workout or body weight more than a day after
  it is left out: do not mark it as sent, and go by `now` from then on. When `now` shows the clock was wrong, send
  again what the last request held.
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

`./review` lists what waits and what was reported, and approves, rejects or removes; `numbers` prints
[how many use the app](#how-many-use-it). It works on the local database;
`./review --remote` works on the real one. Run it without arguments for the commands.

## The database

Migrations are numbered files in `migrations/`: 0002 is the team workouts', 0003 the trainers', 0004 the profile's and the list's `asks`, 0005 the planned workouts', 0006 the messages', 0007 the weekly numbers'.
`0001` to `0007` have run on the real database. **Never edit one that has**; add the next number and add it to `migrations.sha256`. List
queries are files in `src/queries/`, each checked by a test to use an
index (all but the daily job's look through what profiles show); browsing is also measured with 100,000 plans (42 rows read a page, at any depth).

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
  days, as [PRIVACY.md](../PRIVACY.md#what-stays-after-deleting-your-account) says.

## Deploying

Needs the owner's accounts. A first deployment takes all the steps; a later one, the fourth: apply the migrations,
then a plain `npx wrangler deploy`. Messages need [one secret more](../docs/releasing.md#set-up-messages-through-google-once). Once the team object's class is deployed there is no rolling back to a version
from before it, only deploying forward.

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
