# Releasing

Android only installs an update that is signed with the same key as the app already on the phone. That key is the
most important secret of the project. It is never in the repository.

**Never change the application id**, `app.brawno` (`applicationId` in `android/app/build.gradle.kts`). Another id is
a different app, which cannot update this one or read its data.

## Make the key, once

Outside the repository:

```sh
keytool -genkeypair -v -keystore brawno-release.jks -alias brawno -keyalg RSA -keysize 4096 -validity 10000
```

Choose a long password of letters and digits (a backslash would be misread in the properties file). Then note the
certificate's fingerprint, which is not secret:

```sh
keytool -list -v -keystore brawno-release.jks -alias brawno | grep SHA256:
```

## Back it up

Keep the file `brawno-release.jks` and its password:

- the password in a password manager,
- the file in at least two places that would not be lost together, for example the password manager and an
  encrypted drive kept somewhere else.

Open one of the copies with the `keytool -list` command above to see that it works.

## Sign on your own computer

Make a properties file next to the key, outside the repository:

```properties
storeFile=brawno-release.jks
storePassword=…
keyAlias=brawno
keyPassword=…
```

`storeFile` may be relative to the properties file. Point the build at it, or name it `android/key.properties`,
which git ignores:

```sh
BRAWNO_KEY_PROPERTIES=/path/to/key.properties BRAWNO_REQUIRE_RELEASE_KEY=true \
  flutter build apk --release --target-platform android-arm64
```

With `BRAWNO_REQUIRE_RELEASE_KEY=true` the build stops if there is no key. Without it, a build without a key is
signed with the debug key and prints a warning: never share such a file.

## Set up GitHub, once

1. In the repository settings, make an environment named `release`. Add yourself as a required reviewer, and
   allow only tags matching `v*`.
2. Add these secrets to that environment: `BRAWNO_KEYSTORE_BASE64` (the output of `base64 -i brawno-release.jks`),
   `BRAWNO_STORE_PASSWORD`, `BRAWNO_KEY_ALIAS` and `BRAWNO_KEY_PASSWORD`.
3. Add the variable `BRAWNO_CERT_SHA256` with the fingerprint. The release fails without it, and if the APK is
   signed with any other key.
4. Add a rule so that only you can push tags matching `v*`.
5. Under **Security**, turn on **private vulnerability reporting**, which `SECURITY.md` points people to.

## Set up Google for the Drive backup, once

Only for a build with online features, in the Google Cloud project that has the sign-in clients
([service/README.md](../service/README.md)). Checked against Google's documents on 31 December 2026.

1. **APIs & Services**, **Library**: enable the **Google Drive API**.
   ([Google's guide](https://developers.google.com/workspace/drive/api/guides/enable-sdk))
2. **Google Auth platform**, **Data Access**, **Add or remove scopes**: add
   `https://www.googleapis.com/auth/drive.appdata` and save. No other Drive scope.
   ([consent screen](https://developers.google.com/workspace/guides/configure-oauth-consent))
3. **Clients**: there must be an **Android** client with the package name `app.brawno` and the SHA-1 of the release
   key (`keytool -list -v`, as above). To try it with a build of your own computer, add a second Android client with
   the SHA-1 of your debug key.
4. **Audience**: **Publish app**, so the status is **In production**. While it is **Testing**, only the test users you
   list can allow it, at most 100, and each permission ends after 7 days: backups would stop every week.
   ([publishing status](https://support.google.com/cloud/answer/15549945))
5. **Branding**: app name, support address, home page and the address of [PRIVACY.md](../PRIVACY.md) as the privacy
   policy.

**Does Google have to check the app for this scope?** No. Google lists `drive.appdata` as
[non-sensitive](https://developers.google.com/workspace/drive/api/guides/api-specific-auth): no review of the scope,
no warning screen, no limit of 100 users. To show the app's name and logo on Google's question, Google asks for the
lighter [brand verification](https://support.google.com/cloud/answer/13464321), which needs a home page on a domain
you own, with the privacy policy on the same domain.

Then try it on a phone, which no test does: turn the switch on, see that Google asks only for the app's own data in
Drive, finish a workout, bring a backup back, take the permission away in the Google Account and open the page again,
and sign out of Brawno with the switch on. With two Google accounts on the phone, see that Google asks which one, and
then, with the backup on, sign in to Brawno with the second: the backups must stay in the first. Do all of it once with
a release build too (`flutter build apk --release` with both settings), as only that one shrinks the code.

## Version numbers

`version` in `pubspec.yaml` is `name+code`, for example `1.0.1+2`.

- The **name** is what people see: `major.minor.patch`.
- The **code** is what Android compares. It must be higher in every release, or the update will not install.

`appVersion` in `lib/you/settings_page.dart` is the name a second time: change both. The tag is `v` and the name.

## Release

1. Set the new version in both places, merge that into `main`, and wait until its **Check** is green.
2. Tag that commit and push the tag:
   ```sh
   git tag v1.0.1
   git push origin v1.0.1
   ```
3. The **Release** workflow builds the APK for 64-bit ARM, refuses it if it is unsigned or signed with the debug
   key, and makes a **draft** release with the APK and its SHA-256 checksum. It runs the checks first, unless they
   have passed for this very commit on `main`. It can also be started by hand on a version tag.
4. Download the APK from the draft. Install it on a phone over the previous release and see that your data is
   still there.
5. Write what changed in the release notes, in words for the people who use the app, and publish the draft. These
   notes are the changelog; there is no other.

## Check an APK

```sh
tool/check_release_apk.sh brawno-1.0.1.apk <fingerprint>
shasum -a 256 -c brawno-1.0.1.apk.sha256
```

The first uses `apksigner` from the Android SDK (`apksigner verify --print-certs`).

## If the key is lost

There is no way to get it back, and no one can make it again. No later version can be installed over the app
people have. You would need a new key, and everyone would have to **make a backup, uninstall, install the new
app and restore**. Say so clearly in the release notes and the README. Anyone who uninstalls without a backup
loses their history.

**If the key is stolen** rather than lost, and you still have it, Android can move the app to a new key
(`apksigner rotate`). Do that, replace the GitHub secrets, and tell people where the genuine releases are.
