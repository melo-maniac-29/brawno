# Where it stands

2 January 2027. Change this page with every release.

## The two releases

| | What is in it | State |
|---|---|---|
| **1.0.0** | Plans, workouts, exercises, progress and the backup file, in the first look. No online part | [Published](https://github.com/melo-maniac-29/brawno/releases/tag/v1.0.0) on 31 December 2026 |
| **The next update** | A new look and first start, pictures to share, the muscles of the week and the year; and, in a build given the service, everything [with the online part](features.md#with-the-online-part) | Built. Not published |

The deployed service is this source, since 1 January 2027: migrations `0001` to `0006`, team workouts and coaching.
None of those migrations may change any more. `0007`, which counts how many use it, is not deployed yet. Messages wait for the service account key.

## Before the update can go out

In this order. Each ends with how to see that it is done. None needs a key kept in this repository.

- [x] Google: the Drive API, the consent page and the Firebase Android app ([Drive](releasing.md#set-up-google-for-the-drive-backup-once), [messages](releasing.md#set-up-messages-through-google-once)). The owner reports these done; not checked here.
- [ ] `./check` and `service/check` pass on the commit to be released. See: **Check** is green on `main`.
- [x] The website: the rules page the app opens (`/rules`) and a page for planned workout links (`/w/…`).
- [ ] The website, on the day of the release: today's [PRIVACY.md](../PRIVACY.md) and today's steps to delete an account. See: each address shows its page on a computer.
- [ ] The service on an address of our own, and somebody who looks at reports. See: that address answers
  `/v1/plans`, and `./review --remote list` runs.
- [ ] The service account key for messages, given to the service ([step 6](releasing.md#set-up-messages-through-google-once)).
  See: `npx wrangler secret list` names `FCM_SERVICE_ACCOUNT`.
- [x] Migrations `0004`, `0005` and `0006`, then the Worker ([deploying](../service/README.md#deploying)). See:
  `npx wrangler d1 migrations list DB --remote` has none left, and `/v1/me/inbox` answers `signed_out`, not
  `not_found`.
- [ ] Migration `0007`, then the Worker, which also brings the five newest exercises.
- [ ] Give the release build its [online settings](releasing.md#the-online-part-in-a-release). The release workflow
  stops without them. See: the APK shows **Train with others** under
  **You**.
- [ ] Google's consent page says **In production**. See: an account on no list of testers can sign in, on a phone that
  never had Brawno, with the release file. Without this nobody new gets past the first page.
- [ ] With a release build on two phones and two accounts: sign in, the Drive backup and bringing it back, messages with
  the app closed, follow each other, work out together, plan a workout and its alert an hour before, scan a code, one as
  the other's trainer.
- [ ] A new version number, then [release](releasing.md#release). See: the draft APK installs over 1.0.0 and the
  training is still there.

## Known gaps

**Planning a workout**
- A friend's workout can be chosen only if they have published it as a single workout; their own list is not shared.
- In a weekly one, the last planned date cannot be moved alone, and no date past it. Who was asked is not asked again
  about a moved date: they are told, and can leave it out.
- Today says that the others have started only once the app has asked again: when it is opened, at most every 15
  minutes. "Start together" joins them.
- Messages through Google have never run against Google. Without the setup, people see an invitation when they next
  open the app.
- With the app closed, a message about a new time does not move the alert an hour before: it moves when the app is
  next opened.
- If the answer to "Start together" never arrives at all, the others may see somebody who then trains on their own.
- A weekly one is planned eight dates ahead and ends if whoever asked does not open the app for that long.

**Trainers**
- Days in a client's list are counted from what the client's phone last sent. The list says so when the last workout
  it sent is older than the days it counts; when it sent is not known.

**Everywhere**
- About 550 exercises outside our plans have mistakes whose labels nobody has checked one by one.
- No coach has checked the plans, and no doctor or physiotherapist the gentle ones.
- The free plan of Cloudflare ends first at live training: about 320 hours of four people a day, by the price list.
  [More limits](../service/README.md#what-is-known-to-be-limited)

## Not begun

A profile photo of one's own (it needs somebody who looks at reports every day), and gyms.
