# Privacy

This is about the Brawno app. There are two kinds of build:

- **Without online features**, as the first release is: no account, no sign-in and no server of ours.
- **With online features**, which can publish plans and follow people. You can tell by **Profile and publishing**
  under **You**. It works without an account too, and everything below holds for it as well as what is under
  [Online features](#online-features).

## What stays on your phone

Your workouts, routines, weeks, plans, exercises you added, body weight and settings are kept in the app's own
storage on your phone. We cannot see them. There are no ads, no analytics, no tracking and no crash reports.

To choose kilograms or pounds the first time, the app reads the country of your SIM card, or else your phone's
region. It does not send it anywhere and needs no permission for it.

## What the app gets from the internet

The files that draw the 3D figure, and in a build with online features what is under
[Online features](#online-features). Nothing else. It downloads the files from GitHub
(`raw.githubusercontent.com`, the project
[talktofit-3d-exercises](https://github.com/cihataykas/talktofit-3d-exercises)):

- when you open an exercise to see it in 3D,
- during a workout, for the exercise you are on, so that it is ready.

Each file is downloaded once, checked, and kept until you choose **Clear downloads**. The app sends nothing about
you with these requests. As with any download, GitHub receives your IP address, the name of the file, which tells
it which exercise it is, and the time. GitHub's
[privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement)
applies.

Without internet, everything else works, and you see a still picture instead.

## What Android may copy

If backup is turned on in your phone's settings, Android may copy the app's data into your Google account's
backup, or to a new phone when you move. That is between you and Android; the app cannot see those copies. The
downloaded 3D files are left out. You can turn it off in your phone's settings. Do not count on it in place of a
backup file.

## What leaves your phone when you say so

- **Backup** and **Export**: a file with your data goes to the app or place you choose. It is not encrypted.
  A backup holds everything, so treat it as private.
- **Share a plan**: a file with the exercises, sets, notes, title and author name goes where you send it. It has
  no weights and no history.

## Online features

Only in a build that has them. Without an account you can browse and search published plans, open shared links and
see people's profiles. The app then asks our service for what you look at, which includes the words you search for.
If the service cannot be reached, the plans that come with the app are still there.

### Signing in

Asked for only to publish, follow, report, block or be counted. You sign in with Google. Google learns that you
signed in to Brawno. The proof of it that Google gives the app, which the app passes to our service, carries your
email address and name; the service reads neither and keeps neither.

### What the service keeps about you

- That you sign in with Google, and Google's number for you.
- The month from which you are 18, worked out from the month and year of birth you give. Not the date itself.
- What you put in your profile: name, handle, a line, town and links. Anyone can see it.
- Whom you follow and whom you block. Someone you follow can see that you do.
- The plans you publish, which anyone can see with your name and profile. Your notes, weights and history are
  never part of them.
- That you are counted on a plan, only if you say so. Others see the number of people, not who.
- What you report, and what you wrote about it.
- That you are signed in (for 90 days), which changes have been made so that none is made twice (30 days), and how
  many you made today.

Under 13 there is no account. Under 18 no profile is kept, nobody can follow you and you cannot publish.

The service uses your network address to limit how much one address can ask, and does not store it. It keeps no
log of requests; a fault in the service is logged without what you sent.

### What stays after deleting your account

**You**, **Profile and publishing**, **Sign out or delete account**, **Delete account** removes all of the above at
once, with these exceptions:

- A scrambled form of your Google number, which names nobody without the service's secret, with a reason and an
  end date, only if you were refused as under 13 (30 days, so that an honest mistake heals), deleted your account
  while under 18 (until the month you turn 18, so that a new account gets the same age), or a maintainer removed
  your account (no end).
- The same scrambled number with how many changes and sign-ins, and how many things to or from a trainer, you sent
  that day, until the next day.
- A handle you used for 7 days or more, or one a maintainer took away, is held for 90 days so that nobody else
  takes it, and a scrambled form of the id of every plan is kept for good, for the same reason. Neither says whose
  it was.
- Cloudflare keeps recovery copies of the database for 7 days, and of the store of a client's shared training for
  30 days, so for that long deleted data still exists in them.
- Plans that others saved to their phones stay there.

Sessions, the notes that stop a change being made twice and used sign-in codes are removed by a daily job when they
run out.

### If you have a personal trainer, or are one

Only if you accept a trainer's invitation, and only if you are 18 or older. You see who it is and what they will
see before you accept. From that day on the service keeps a copy of these, for your trainer:

- your week, the dates you change in it, and your finished workouts (exercises, sets and times),
- and, only if you turn each on: workouts finished earlier, your body weight, and your notes.

Your trainer can change your week and coming days. You see what they changed. They see your name and profile.

Turning one of the three off deletes it from the service; to keep your notes out afterwards, a fingerprint of each
note you shared stays until coaching ends. Ending, which either of you can do at any time, stops them reading at once
and deletes everything the service kept of your training for them, normally at once and otherwise within minutes.
Blocking them or deleting either account does too. Deleted training can still be restored by Cloudflare's recovery
for up to 30 days.
The trainer's app also keeps a copy on their phone, to work without internet. When it ends, their app erases it,
unless you say they may keep it. We can ask their app to erase; we cannot undo screenshots, notes they made
themselves or a changed app.

The service also keeps that you are linked, since when, which days of this week had a workout and when you last
trained, and how many things you sent today.

### Who else is involved

The service runs on [Cloudflare](https://www.cloudflare.com/privacypolicy/), which receives your network address
and handles the requests and the database. Sign-in is by [Google](https://policies.google.com/privacy). Links on a
profile open in your browser and are then between you and that site.

### What is kept on your phone for it

The sign-in, encrypted with a key that never leaves the phone and left out of Android's backups. In the app's data,
and so in Android's backups but not in a Brawno backup file: changes not yet sent, which of your routines and
weeks you published, and the plans you are counted on. Signing out throws away what has not been sent, and so
does moving to a new phone.

## Notifications

The alert at the end of a rest is made on your phone. You can turn it off.

## Deleting

Uninstalling the app, or clearing its storage in Android's settings, deletes its data from the phone. Files you
shared and Android's own backups are not deleted by this. Nor is an online account: delete it in the app first.

## Questions

Open an [issue](../../issues) on GitHub. Issues are public, so put no personal data in them.
