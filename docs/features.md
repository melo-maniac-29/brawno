# What Brawno does

Each part with what it promises and where it is, as built in this source. [status.md](status.md) says which of them are
released.

## Without an account

Everything here works without internet, except the first look at a 3D figure.

### First start

A welcome page, then where you train, on how many days, and whether you have lifted before. Then one plan is offered,
with others to choose from. One can instead make their own, skip to a workout, or bring a backup back.
`lib/first`, `lib/plans/choose_page.dart`

### Today

The week over it, then the day: its workout with every exercise and the weight it will be offered, or rest with what
comes next. The first week begins with the plan's first workout, whatever day it is. "Something else" has at most
four rows, in the order of a bad day: a shorter one (the first four exercises, nothing else changed), a lighter one,
tomorrow, or rest, without changing the plan. Another workout for the day is behind the week. After a long break the
day is offered
lighter. `lib/week/today_page.dart`

### Plans

24 plans come with the app: gym, dumbbells or no equipment, 1 to 6 days. A plan is one workout for each day of the week.
Each day can get another workout, move, or become a rest day, every week or only once. Plans can be sent and opened as
a [file](plan-format.md). `lib/plans`, `lib/week`, `assets/plans`

### A workout

- One set at a time: weight, times, "Done". Last time's numbers are filled in.
- After the first set of an exercise never done before, the rest asks "Too light", "About right" or "Too heavy", and
  the next sets go one step up or down. Nothing has to be answered.
- The rest is counted while a line fills, and the phone says when it is over, also with the screen off.
- While a rest runs the lock screen shows the time left and the next set, with "+30 seconds" and "Skip". Android
  counts it: nothing of the app runs meanwhile. `lib/workout/rest_alert.dart`
- With a barbell, a set says which plates go on each side. Settings has what the empty bar weighs.
  `lib/workout/plates.dart`, `rust/core/src/offer.rs`
- "Machine taken?" offers an exercise for the same muscles, or puts this one later.
- Warm-up and stretch have their own parts. A warm-up alone does not count as a workout.
- It is saved after each set. A closed app or an empty battery loses nothing that was ticked.

`lib/workout`; the rules are in `rust/core/src/workout.rs`

### Exercises

Opened from Plans ("Exercises", top right). 695 exercises, each with a 3D figure, the muscles it works, and for most of them common mistakes shown on the figure.
Those of our plans also have a few short steps. One can add one's own. `lib/library`, `assets/catalog.json`,
`assets/how.json`

### You

How many workouts since when, weeks in a row, what got stronger, a calendar, every past workout (it can be
corrected), each exercise over time, body weight, the muscles trained this week, and the year. `lib/you`, `lib/progress`

### Sharing a picture

A workout, a week, the year or one lift of the year as a picture. A workout's can have one's own photo behind it, and
the weights can be left out. The picture is made on the phone and goes only where the person sends it. `lib/share`

### Backup

One [file](backup-format.md) with everything, or a table of all sets for a spreadsheet. Bringing one back checks it
first, asks, and keeps a copy of what was there. `lib/progress/backup_page.dart`, `rust/core/src/backup.rs`

## With the online part

Only in a build with a service address ([how](../service/README.md#the-app-with-it)). Such a build asks for a Google
sign-in before it is first used, once: after that training needs neither the account nor the internet, and only signing
out or deleting the account asks again. Nothing else below is needed to train. It counts accounts and the weeks the app
was opened. `lib/online/gate_page.dart`

Under 16 there is no account; profiles, publishing, training together and trainers are for
people of 18 and over.

### Backup to Google Drive

Into the hidden folder of the person's own Drive that only Brawno can open. Straight from the phone, never through our
service, and without a Brawno profile. After a workout, and otherwise at most once a day after a change. It belongs to
the Google account chosen for it: if another one answers, nothing is saved, listed or deleted. Each phone keeps the
newest backup of its last three days with one. `lib/progress/drive.dart`, `drive_api.dart`, `drive_phone.dart`,
`DrivePart.kt`

It is offered once, on the Done page of the second workout. The app asks three things by itself, one at a time: the rest
alert at the first rest, this, and the training-day alert after the third workout. `lib/workout/questions.dart` holds
the order.

### Profile and avatar

A name, a username, one line, a town, up to five links, and an avatar put together from flat parts. Three graphs, each with its
own answer to "Who sees it?", all "Nobody" at first:

| Graph | Can be seen by |
|---|---|
| My year: how many workouts in each week | Nobody, friends, anyone |
| One exercise over time | Nobody, friends, anyone |
| My week: which days, and what is on today | Nobody, friends |

The first two hold only weeks that are over, so nobody can work out a day from them. `lib/online/shown.dart`,
`see_page.dart`, `graphs.dart`, `lib/you/avatar_page.dart`, `lib/ui/face.dart`

### Friends

Friends has its own tab, with a dot when something waits for an answer; under 18 there is none.
Two people are friends in one step: one shows their code, the other reads it with the phone's own camera and adds
them. By a username or a link one asks, and the other accepts. Nobody is found by name or suggested. One can take back
what one asked, say no, remove a friend, block and report. Under 18 one follows people to use their plans, and is nobody's friend.
"Friends this week" shows the days of those who show their week, in no order of merit. `lib/online/people_page.dart`,
`add_page.dart`, `person_page.dart`, `lib/meet/friends_week_page.dart`

### Published plans

A plan can be published for others to find. A person looks at an author's first one before it is listed.
`lib/online/publish_page.dart`, `published.dart`

### Workouts together

Up to eight people do a workout at the same time, each on their own phone. One line in the workout says where the
others are; the page Together shows everybody's sets. Three words can be sent: "Go!", "Nice!", "Strong!". Weights can be
hidden. One's own workout never waits for the others or for the connection. `lib/team`, `service/src/room.rs`

### Planning a workout together

"Saturday 18:30 with Anu and Vishnu": a day, a time, a workout (one of one's own, a ready one, or one a ticked friend has published) and friends, once or every week. Those asked answer "I'm
coming" or "I can't". A new time asks everybody again. The own plan stays underneath, and cancelling gives the day
back. One date of a weekly one can be moved alone, and Today says who has started. The phone reminds an hour before. Others get a code to type, or a link that opens the same page. `lib/meet`, `service/src/meet.rs`

### Alerts from other people

In a build set up for it, and after a yes: the phone says when somebody asks, answers, changes or cancels a planned
workout, when it starts, and when a trainer changes the plan. The message itself holds no names and no training.
**Settings**, **Alerts** switches them. `lib/online/push.dart`, `android/app/src/push`, `service/src/push.rs`

### Personal trainers

- **The client** says yes with a code, after reading what the trainer sees. Earlier workouts, body weight and notes are
  extra switches, off at first. Every change is shown, and the old one can be asked back. Either side can end it, and
  that deletes the trainer's copy.
- **The trainer** sees who needs them today, changes exercises, sets and reps, and gives plans. The weights stay the
  client's own.

`lib/coach`, `rust/core/src/coach.rs`, `coach_book.rs`, `service/src/coach.rs`, `coach_store.rs`

### Account

Sign out, sign out everywhere, blocked people, and delete. Deleting removes what the service holds; the workouts on the phone
stay. [PRIVACY.md](../PRIVACY.md#what-stays-after-deleting-your-account) lists what remains and for how long.
