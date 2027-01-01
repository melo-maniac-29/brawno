# People: profiles, publishing, team workouts, trainers and gyms

Builds on "Online features" in [the main design](2026-12-28-fit-app-design.md); that section still holds except where this one says otherwise. Screens 14 to 16 of the week design, which is in git's history.

## What the owner asked for

- Anyone can publish a plan. People follow each other, see each other's public plans and invite each other to team workouts.
- Profiles have links such as Instagram and LinkedIn.
- Personal trainers have people under them and plan for them. Gyms have trainers, who have people.
- Free now. Trainers and gyms pay later. It must scale and be simple enough for every age.

## One idea

**The week is the unit everywhere.** A shipped plan, a published plan, a friend's plan and what a trainer gives a client are all the same seven days, in the same plan file, shown by the same screens.

**One kind of account.** Nobody is "a trainer account" or "a gym account". Coaching is a relation between two people, and a gym is a group that people have a role in. One person can train alone, coach three people, be coached by someone else and belong to two gyms.

## What is stored where

| Data | Where | Why |
|---|---|---|
| Your own training | Your phone, and your own Google Drive if you want | We never see it |
| Profile, links, follows, published plans, reports | D1, one shared database | Public or small, and has to be searched |
| Coaching and gym relations | D1 | Every permission check starts here |
| Training shared with a trainer | One Durable Object for each client | Private, grows forever, and only ever read one person at a time |
| A team workout | One Durable Object for each session, removed after | Lives for an hour |

A D1 database has a fixed largest size, so nothing that grows with every set ever done goes in it. Each client's training is its own small store, so one large gym cannot slow anyone else, and deleting a person is deleting one store.

## Who may see and do what

| | Public plans and profile | Your workouts | Change your coming days |
|---|---|---|---|
| Anyone | yes | no | no |
| Someone who follows you | yes, and is told about new plans | no | no |
| Someone in your team workout | yes | that session only | no |
| Your trainer | yes | from the day you accept, unless you share earlier ones | yes |
| Gym owner | yes | no, only whether planned days were done | no, can only give you another trainer |

- Every request is checked in one function, `may(who, action, about)`, against the relations. No screen or endpoint decides for itself.
- **Accepting:** a trainer invites with a link or code. The client sees in plain words what will be shared, and accepts. Either side can end it at any time; reading stops at once, and the client chooses whether the trainer's copy is deleted.
- **A trainer's changes** apply directly to coming days, as agreed. The client sees "Rahul changed Thursday" with old and new, and can ask for it back. Finished workouts are never touched, and changes made offline are kept: if both changed the same day, the trainer's plan wins for the plan and the client's log always wins for what was done.
- **Under 18:** no team workouts (an invitation needs two who follow each other, and nobody can follow someone
  under 18), no public profile (no handle, name, line, town or links are stored), no following by strangers, and coaching only after a parent agrees. A name is asked for only once coaching needs one. Turning 18 makes nothing public: that takes saving a profile, and follows made before stay out of followers lists unless made again. Under 13: no account. The app itself works for everyone without one. Check the rules for India and the EU again before release.

## Profiles

Name, short line, town (optional), picture from a set of exercise poses or letters at first (no uploads, so nothing to moderate), up to five links. Links must be https to a name in Latin letters, are shown by their address (no names of their own, which could pass for another site), and open in the browser. "Trainer" on a profile is the person's own claim. The app never shows a tick or "verified" until we really check certificates.

## What the privacy notice has to say

- Stored about a person: the sign-in provider and its id for them (no email address, no name from Google), the month from which they are an adult (not the birth date), what they typed into a public profile, whom they follow and block, what they publish and report.
- Deleting the account removes all of it, with these exceptions:
  - A keyed hash of the sign-in, a reason and an end date, in three cases only: someone refused as under 13 (30 days, so that an honest mistake heals), a deleted account under 18 (until the month they turn 18, so that a new account gets the same age), and an account a maintainer removed (no end). Without the service's secret the hash names nobody.
  - The same hash with the number of changes and sign-ins the account made that day, until the next day, so that starting again does not reset the daily limits.
  - A handle that was used for 7 days, or taken away by a maintainer, is held for 90 days after it is given up, and a hash of every plan id is kept for good, so that neither can be taken over. Neither says whose it was.
  - Cloudflare's database can be restored to any point of the last 7 days, which still holds deleted data.
- Sessions, the notes that stop a write happening twice (30 days) and used sign-in codes are removed by a daily job.
- A team workout, for as long as it runs and 6 hours at the most:
  - In the database: who is in it, who is invited, its code, and the keyed hash of the sign-in of anyone the host
    removed. That last one stays until the session is over even if their account is deleted.
  - In the session's own store: the routine, and for each member their name and handle, where they are, the sets
    they did with reps and, unless hidden, weight. Hidden weights are never stored.
  - All of it is removed when the session ends; what is about one person also when they leave, delete their account
    or sign out everywhere. Cloudflare can restore such a store to any point of the last 30 days, which still holds
    deleted data.
  - The number of sessions started and codes tried that day, with the account.

## Money, later

- People: free. Trainers: free up to a few clients, then a monthly price by active clients. Gyms: one price covering their trainers.
- Clients pay their trainer directly. We never hold other people's money.
- A subscription bought inside the Play app generally uses Google Play billing. A web page for gyms is separate. Check the current rules when building.
- From day one the service records which plan (free) an account is on and counts active clients, and `may()` can say "over the limit". Nothing else is built for money yet.

## Service

- One Rust service on Cloudflare Workers, API under `/v1`, using the same `rust/plan` crate as the phone to check plans. Rust types for the API live in one crate used by both sides.
- Ids are random, never counted. Lists are pages with a cursor. Every write carries an id made by the phone, so sending it twice does nothing twice.
- The phone keeps a queue of changes to send. Without internet everything still works and catches up later.
- Limits for each account and address. Report, block, delete my account and everything in it, inside the app.
- Counts such as "1,240 people train with it" are counted once for each account, only with consent.
- Runs fully on a developer's machine, with tests against a real local copy, so building needs no account.

## Trainers

- One trainer for each client, adults on both sides. An invitation is a single-use code for 7 days, or one for a
  mutual follow.
- From the day of accepting: the week, date changes and finished workouts. Earlier workouts, body weight and notes are
  three separate choices, off unless turned on; turning one off deletes it from the service.
- Ending always deletes the service's copy (Cloudflare's recovery can restore it for up to 30 days). The client chooses whether the trainer's phone keeps what it has; the app
  can be asked to erase, screenshots cannot be undone. If the trainer ends it, it is erased.
- "Ask for it back" is a request: the trainer gives it back or says no. The client can also change their own plan once
  they have seen the change.
- The service: D1 holds the relation and what a trainer's list shows (days done this week, last trained); each
  client's training is in their own Durable Object. 2,000 items a person a day, of any kind. Ending, sharing less and
  blocking are never stopped by a day's limit.

For the privacy notice, on top of the list above: the relation, the list's summary, the client's shared training and
the 30 days its recovery copies last, and a count of items sent that day under the keyed hash of the sign-in until the
next day.

## Order

1. Google sign-in and Drive backup, which needs no service.
2. Service: accounts, profiles, follow, publish, browse, report, delete.
3. Team workouts.
4. Trainers: invite, accept, give a week, see what was done, change coming days.
5. Gyms: roles, trainers, moving a client to another trainer.
6. Money.

Each step is useful alone and gets its own plan. 2 to 5 are built and tested on the developer's machine first.

## Needs the owner

- Google Cloud project with a sign-in screen (their Google account).
- `wrangler login` for Cloudflare, once the service passes its tests. A web address of our own before many people use it.
- The final app name for the stores (application id), because Google sign-in is tied to it.
