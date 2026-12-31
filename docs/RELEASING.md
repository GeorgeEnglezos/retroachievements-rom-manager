# Releasing

Publish a GitHub release with a tag like `v1.2.0`. The [workflow](../.github/workflows/build.yml) runs the tests, builds every platform and uploads the files to the release. The version comes from the tag.

The release is public before its files are ready. To hide it from the app's update check until then, publish it as a pre-release and clear that box when the files are there (winget is skipped for a pre-release).

To rebuild one platform of a release, open Actions > Build Multi-Platform > Run workflow, and give the tag and the platform.

## Android signing key

Android only installs an update signed with the same key as the installed app, so every release needs this one. Make it once, in PowerShell. keytool (part of the JDK) asks for a new password:

```powershell
keytool -genkeypair -keystore "$HOME\rarm.jks" -alias rarm -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=RARM"
```

Keep the file out of the repository, and back it up together with its password. If either is lost, installed apps can't be updated anymore: everyone has to uninstall and install again.

Give both to GitHub Actions as secrets, from the repository's folder. The second command asks for the password:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$HOME\rarm.jks")) | gh secret set ANDROID_KEYSTORE
gh secret set ANDROID_KEY_PASSWORD
```

To sign local builds with it too, make `android/key.properties` (git-ignored). Use forward slashes in the path, and write a backslash in the password twice:

```properties
storeFile=C:/Users/you/rarm.jks
password=your password
```

Without the key, a local build or a test build on GitHub gets a debug key, and a release's Android build fails. So does rebuilding a tag from before the key was added. An app signed with another key has to be uninstalled once before a release installs.

## TheGamesDB key

Artwork downloads use RARM's own key for [TheGamesDB](https://thegamesdb.net). Log in there and open [API Key](https://api.thegamesdb.net/key.php). Take the **public** key: it is the one meant for apps, and its monthly limit is counted per internet connection. Never use the private one.

Give it to GitHub Actions as a secret. The command asks for the key:

```powershell
gh secret set TGDB_KEY
```

For local builds, put it in a git-ignored file named `.env.json`:

```json
{ "TGDB_KEY": "your public key" }
```

and build with `flutter build windows --dart-define-from-file=.env.json`. A build without the key works, with downloads turned off, but a release without the secret fails.

The secret keeps the key out of the repository. It can still be read out of a finished app, as with any app that uses this site.
