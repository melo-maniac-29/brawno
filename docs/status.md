# Where it stands

2 January 2027. Change this page with every release.

## The releases

| | What is in it |
|---|---|
| **[1.1.1](https://github.com/melo-maniac-29/brawno/releases/tag/v1.1.1)**, 2 January 2027 | A new look and first start, signing in, pictures to share, the muscles of the week and the year, newer 3D movements, and everything [with the online part](features.md#with-the-online-part) |
| **[1.0.0](https://github.com/melo-maniac-29/brawno/releases/tag/v1.0.0)**, 31 December 2026 | Plans, workouts, exercises, progress and the backup file, in the first look. No online part |

The deployed service is this source, with the migrations `0001` to `0007`. None of them may change any more.

## Still open

- [ ] The service account key for messages, given to the service ([step 6](releasing.md#set-up-messages-through-google-once)).
  Until then no phone gets a message; the app shows what is new when it is opened. See: `npx wrangler secret list` names
  `FCM_SERVICE_ACCOUNT`.
- [ ] The service on an address of our own, and somebody who looks at reports: `./review --remote list`.
- [ ] Two phones and two accounts: follow each other, train together, plan a workout and its alert an hour before, scan
  a code, one as the other's trainer, and the Drive backup brought back. Signing in and a profile were tried on a phone.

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
