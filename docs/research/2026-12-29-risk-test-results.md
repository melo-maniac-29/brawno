# Risk test results

Date: 2026-12-29. Device: Nothing A069, Android 17. Flutter 3.50.1, profile build, arm64.
Code: branch `spike/android-risk-test`, folder `spike/`. Throwaway.

**Result: passed. Flutter, a Rust core and the stock 3D player work together on this phone.**

| Check | Result |
|---|---|
| 3D plays inside a Flutter sheet, turns by dragging, shows a mistake | Yes |
| 3D frame rate (clips are 30 fps) | 29–30 fps; occasional gaps of 50–122 ms |
| Flutter frames within 16.7 ms while 3D plays | 100% |
| Same, in batches that include the sheet opening or closing | 96.7–98.4%; worst frame 26.7 ms |
| Open and close 10 times | No crash; 319 MB average closed over the last 5, 354 MB after the first |
| Set saved by Rust after force-stop | Still there |
| Downloaded exercise with network blocked | Plays |
| Nothing downloaded and network blocked | Retry shown; works once network returns |

## Limits of this test

- One fast phone and one exercise. A slower phone has not been tried.
- About 320 MB stays in use after the 3D view is closed. Not a leak in this test, but high for a phone
  with little memory. Find out how much is the 3D player and how much is Flutter.
- The 16.7 ms budget is for 60 Hz. This phone's screen ran faster, about 90 frames per second here.
- Battery use and heat were not measured.

## Carry into the real app

- The 3D view needs hybrid composition (`initExpensiveAndroidView`).
- Call `onPause()` on the player when its view is removed.
- The player's light background looks wrong in a dark app; set its dark theme.
- Bench press needs 9 files, 3.4 MB, with the body, picture and equipment shared by other exercises.
