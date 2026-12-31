# Where it stands

31 December 2026. Change this page with every release.

## The two releases

| | What is in it | State |
|---|---|---|
| **1.0.0** | Everything [without an account](features.md#without-an-account), in its first look | [Published](https://github.com/melo-maniac-29/brawno/releases/tag/v1.0.0) on 31 December 2026 |
| **The first update** | New pages for plans, progress and sharing; and everything [with the online part](features.md#with-the-online-part) | Built, joined and reviewed. To be tried on phones |

The service that is deployed is older: it has migrations `0001` to `0003`. `0004`, `0005`, `0006` and this Worker have to go out before
the update does.

## Before the update can go out

- [ ] Apply `0004`, `0005` and `0006`, then deploy the Worker.
- [ ] Set up [messages through Google](releasing.md#set-up-messages-through-google-once), and try them with two phones.
- [ ] Turn on Google's Drive API and publish the sign-in page ([steps](releasing.md#set-up-google-for-the-drive-backup-once)).
- [ ] On a phone: sign in, back up to Drive and bring it back, scan a code, the reminder an hour before.
- [ ] With two people and two phones: follow each other, train together, plan a workout, one as the other's trainer.
- [ ] The website: rules, how to delete an account, and that the app opens its links.
- [ ] The service on an address of our own, and somebody who looks at reports.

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
