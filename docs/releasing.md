# Releasing

## The GitHub workflow

`.github/workflows/android.yml` runs for every push and pull request that changes
code, and by hand from the **Actions** tab. It runs all engine and app tests and
builds the APK. The APK is at the bottom of the run's page under **Artifacts**.

A tag that starts with `v` also makes a GitHub release with the APK, if all tests
pass:

    git tag v1.0.0
    git push origin v1.0.0

Before that, write `docs/releases/v1.0.0.md`: what has changed for the user, with a
few screenshots from `docs/images/`. Link them by their address at the tag, such as
`https://raw.githubusercontent.com/MihajloPi/SignalQuest/v1.0.0/docs/images/main.png`.
It becomes the text of the release, which is not made without it.

Set the visible version in `app/pubspec.yaml` too. The internal version code is
the number of the workflow run.

## Signing key

Android installs an update only if it has the same key as the installed version.
Without a key of your own, every workflow run signs with a new throwaway key, and
users must uninstall the old version, which deletes their logbook and settings.
So set a key before the first release.

1. Make a key, once, and answer the questions:

       keytool -genkeypair -v -keystore signalquest.jks -alias signalquest \
         -keyalg RSA -keysize 4096 -validity 10000

2. Keep the file and its password in a safe place, with a backup. A lost key
   cannot be replaced. Never commit it.
3. On GitHub, under **Settings > Secrets and variables > Actions**, add:

   | Secret | Value |
   | --- | --- |
   | `ANDROID_KEYSTORE_BASE64` | output of `base64 -w0 signalquest.jks` |
   | `ANDROID_KEYSTORE_PASSWORD` | password of the file |
   | `ANDROID_KEY_ALIAS` | `signalquest` |
   | `ANDROID_KEY_PASSWORD` | password of the key |

To sign on your own computer, set `ANDROID_KEYSTORE` to the path of the file and
the other three as above.

## Application ID

The ID is `io.github.mihajlopi.signalquest`. Android treats an app with another ID
as a different app, so it must never change after the first public release.

## Store texts

`fastlane/metadata/android/en-US/` holds the title, the descriptions and the
changes of each version in the layout that F-Droid and the Google Play tools read.
For Google Play, declare the microphone foreground service (receiving while the
screen is off) and give a public address of `docs/privacy.md`.

## The support link

The workflow builds with `--dart-define=SUPPORT_LINK=true`, which shows a
card with Ko-fi and GitHub Sponsors at the end of the settings. Build without it for Google Play: apps
with links to donation pages have been rejected there. The store texts must not
mention the page either.

## The update check

At each start the app looks for the latest release on GitHub. Build with
`--dart-define=UPDATE_CHECK=false` for Google Play and F-Droid, which install updates
themselves.

## Before a release

- Update `CHANGELOG.md` and the version.
- Check `docs/licensing.md` if a library was added.
- Keep the tag: the source of every published APK must stay available (GPL).
