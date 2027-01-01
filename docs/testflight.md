# Shipping Cairn to TestFlight

GitHub Actions builds Cairn and uploads it: `.github/workflows/ios-testflight.yml` runs the fastlane lane `beta` in `app/fastlane/Fastfile`. It follows the setup of [cosmos-transit-ui](https://github.com/anhvule/cosmos-transit-ui/blob/main/CI_CD_SETUP.md). Different here:

- It runs on GitHub's `xcode-27` machines, because Cairn needs the iOS 27 SDK.
- It needs **two** provisioning profiles: one for Cairn, one for the `WeightsDownloader` extension. Both need the app group.
- The finished app isn't kept as a download on GitHub, because this repository is public.

## Set up once

### 1. Identifiers

At [developer.apple.com → Identifiers](https://developer.apple.com/account/resources/identifiers/list):

1. Add an **App Group**: `group.dev.anhvule.cairn`.
2. Add an **App ID** (type App, explicit): `dev.anhvule.Cairn`. Turn on **App Groups**, choose Configure and tick the group.
3. Add a second **App ID** the same way: `dev.anhvule.Cairn.WeightsDownloader`, with the same group.

### 2. The app in App Store Connect

[App Store Connect → Apps](https://appstoreconnect.apple.com/apps) → **+** → New App: iOS, bundle ID `dev.anhvule.Cairn`, any SKU. App names are unique across the store, so "Cairn" may be taken. The name under the icon stays "Cairn" either way.

### 3. Two profiles

At [Profiles](https://developer.apple.com/account/resources/profiles/list) → **+** → Distribution → **App Store Connect**. Make one for each App ID, both with the Apple Distribution certificate that cosmos-transit-ui uses. Download both.

If an App ID changes later, for example its app group, make its profile again.

### 4. Secrets

The first six have the same values as in cosmos-transit-ui. GitHub doesn't show a saved secret, so they have to come from the original files.

| Secret | Value |
|---|---|
| `APPLE_TEAM_ID` | 10-character team ID |
| `APP_STORE_CONNECT_KEY_ID` | ID of the API key |
| `APP_STORE_CONNECT_ISSUER_ID` | issuer ID, above the list of keys |
| `APP_STORE_CONNECT_PRIVATE_KEY` | the text of the `.p8` file, with its BEGIN and END lines |
| `IOS_DIST_CERTIFICATE_BASE64` | the distribution certificate with its key (`.p12`), in base64 |
| `IOS_DIST_CERTIFICATE_PASSWORD` | the password of the `.p12` |
| `IOS_PROVISIONING_PROFILE_BASE64` | the profile for `dev.anhvule.Cairn`, in base64 |
| `IOS_EXTENSION_PROVISIONING_PROFILE_BASE64` | the profile for `dev.anhvule.Cairn.WeightsDownloader`, in base64 |

Set them from the folder that has the files. The first four commands ask for the value:

```bash
gh secret set APPLE_TEAM_ID -R anhvule/cairn
gh secret set APP_STORE_CONNECT_KEY_ID -R anhvule/cairn
gh secret set APP_STORE_CONNECT_ISSUER_ID -R anhvule/cairn
gh secret set IOS_DIST_CERTIFICATE_PASSWORD -R anhvule/cairn
gh secret set APP_STORE_CONNECT_PRIVATE_KEY -R anhvule/cairn < AuthKey_XXXXXXXXXX.p8
base64 -i distribution.p12 | gh secret set IOS_DIST_CERTIFICATE_BASE64 -R anhvule/cairn
base64 -i Cairn.mobileprovision | gh secret set IOS_PROVISIONING_PROFILE_BASE64 -R anhvule/cairn
base64 -i WeightsDownloader.mobileprovision | gh secret set IOS_EXTENSION_PROVISIONING_PROFILE_BASE64 -R anhvule/cairn
```

If the `.p8` is gone, make a new key (Users and Access → Integrations, role App Manager). If the `.p12` is gone, export the certificate again in Keychain Access → My Certificates, on the Mac that has its private key.

## Ship a build

Actions → **iOS — TestFlight** → Run workflow, or:

```bash
gh workflow run ios-testflight.yml -R anhvule/cairn
```

GitHub only offers this once the workflow is on `main`. When Apple has processed the build, it appears under TestFlight in App Store Connect. The first time, add yourself there to a group for internal testing. Internal testers need no review by Apple.

The build number is the number of the run and the attempt, such as `12.1`. The version is `MARKETING_VERSION` in the Xcode project.

## When it fails

| Message | What to do |
|---|---|
| `Secret … is missing or empty` | Set it (step 4). |
| `… lacks the app group` | Add the group to that App ID, then make and set the profile again. |
| `… is a development or ad hoc profile` | Make one of the type App Store Connect. |
| `… holds no valid Apple Distribution certificate` | Export the `.p12` again from My Certificates, so that it contains the key. An expired certificate gives this too. |
| `Provisioning profile … doesn't include signing certificate` | The profile was made with another certificate. Make it again with the one in the `.p12`. |
| Xcode 27.3 not found | GitHub replaced it. Change `XCODE_VERSION` in the workflow to one from [this list](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md). |
