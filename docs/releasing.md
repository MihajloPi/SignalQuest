# Releasing

## The GitHub workflow

`.github/workflows/android.yml` runs for every push and pull request that changes
code, and by hand from the **Actions** tab. It runs all engine and app tests and
builds the APK. The APK is at the bottom of the run's page under **Artifacts**.

A tag that starts with `v` also makes a GitHub release with the APK, if all tests
pass:

    git tag v1.0.0
    git push origin v1.0.0

Set the visible version in `app/pubspec.yaml` first. The internal version code is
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

The ID is still `org.fldigi.fldigi_mobile`. Android treats an app with another ID
as a different app, so a change loses the data of installed versions. Decide on
the final ID before the first public release.

## Before a release

- Update `CHANGELOG.md` and the version.
- Check `docs/licensing.md` if a library was added.
- Keep the tag: the source of every published APK must stay available (GPL).
