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
