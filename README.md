### Build from a fresh clone

On this branch, Ionic Portals, Live Updates, Capacitor and the Capacitor plugins come from one EGYM package, the EGYM MWA SDK `@egym-private/mwa-sdk`. The app also installs the SDK's navigation plugin, `@egym-private/capacitor-mwa-navigation`. Both packages are in EGYM's private npm registry on JFrog, so the build needs a JFrog token: an EGYM developer uses their own token, and a partner uses the read-only token that EGYM gives them.

1. Set `EGYM_NPM_TOKEN` to the token in the shell. The committed `.npmrc` reads the token from this variable, so never put the token in a file of the repo:
   ```bash
   export EGYM_NPM_TOKEN=<your JFrog token>
   ```
2. Install the npm packages with Node 22 or later:
   ```bash
   npm ci
   ```
   An `E401` or `E404` error for an `@egym-private` package means that `EGYM_NPM_TOKEN` is missing or not valid.
3. Open `egym-ios-mwa-reference.xcodeproj` in Xcode and run the app on a simulator. Xcode links the package as a local Swift package from `node_modules/@egym-private/mwa-sdk`.

Run `npm ci` again after any change to `package.json` or `package-lock.json`. The package's Swift code comes from `node_modules`, so Xcode builds whatever version is installed there.

To update the two packages, update the SDK first, and then install the plugin range that the new SDK asks for. Then `node_modules` keeps one copy of the plugin, and `npm ls` lists one version. Do not use `npm update` for these two packages, because it keeps the plugin in the range of `package.json`:

```bash
npm install @egym-private/mwa-sdk@latest
npm install "@egym-private/capacitor-mwa-navigation@$(node -p "require('@egym-private/mwa-sdk/package.json').dependencies['@egym-private/capacitor-mwa-navigation']")"
npm ls @egym-private/capacitor-mwa-navigation
```

Each MWA button calls `EgymMwa.open` from the package (`ContentView.swift`). The package shows the MWA full screen and closes it on `dismiss`. Before each open it syncs the MWA's live update, as the BMA apps do, so the first open on a fresh install is not empty: a loading view shows until the newest build is on the device. The sync waits at most 30 seconds. After that, or when the sync fails, the package opens a build downloaded earlier, and with none it shows "Try again" and "Close".

### Log in as a BMA user (optional, EGYM internal)

By default the app opens the MWAs with a sample context and no login. To run Workouts and NFC as a real member of a BMA (Galaxy) brand, add a local config file before you build:

1. Copy the example into the app folder:
   ```bash
   cp BMALogin.example.json egym-ios-mwa-reference/BMALogin.json
   ```
2. Set its three keys:
   - `galaxyURL`: the Galaxy host of the member's brand.
   - `mwaApiURL`: the mwa-api host of the same environment. The MWAs send every request there.
   - `liveUpdateChannel`: the Appflow channel that Workouts and NFC load from.
3. Run the app and log in with the member's email and password.

The app then logs in at Galaxy, gets the member's MWA token from Galaxy, and passes it as `authToken` in the initial context of Workouts and NFC, as the BMA apps do. When an MWA asks for a new token, the app gets a fresh one from Galaxy and publishes it on the shared Portals channel, and the package passes it on to the MWA. When Galaxy ends the session (401 or 403), the app calls `EgymMwa.close()`, so every package screen closes and the login form shows. Bioage keeps the sample context and the `reference` channel.

`BMALogin.json` is git-ignored and holds no password or token. Never commit it. Without it, the app starts with no login screen, exactly as before.

### Run the MWAs as an RMWA partner member (optional, EGYM internal)

A partner app opens the MWAs with a member ID token instead of a BMA login. The RMWA mode does the same on ext-1, and on production for a few test members: you pick a local profile on the start screen, and Workouts and Bioage open as that partner member.

1. Get the shared ext-1 key once. In a clone of egym/mwa-api, run `./scripts/setup-member-id-test-key.sh`. It saves the key to `~/.egym/member-id-jwt/egym-member-id-ext-1.key`.
2. Write a profile. The script signs a fresh token with the key and writes `egym-ios-mwa-reference/RMWAProfiles/<profile>.rmwa-profile.json`:
   ```bash
   scripts/rmwa-profile.sh --profile ext-1-rmwabrand --client-id rmwabrand --gym-location 999 \
     --member-id <partner member ID> --email <any email> --channel rmwadevelop
   ```
   - `--member-id` is the member's ID in the partner system. The script puts it into the token, never into the file as plain text.
   - `--email` is required: the MWAs wait for an email before they sign in. They check the member by the token, so an `example.com` address works.
   - `--channel` is the Appflow channel of the MWAs, `reference` by default on ext-1.
   - `--ttl` sets how long the token is valid: 1 hour by default, at most 24 hours.
3. Run the app from Xcode. Debug builds copy the profile files into the app; Release builds leave them out.
4. On the start screen, pick the profile under "Sample context", then tap "Workouts MWA" or "Bioage MWA". The app sends `clientId`, `gymLocation`, `email`, the token as `memberId`, and the mwa-api host of the profile's environment as `url`.

When the token has expired, the app opens nothing and asks you to refresh. Run `scripts/rmwa-profile.sh --refresh` to sign new tokens for every profile, then run the app again. The app also lists every file it cannot read, with the reason.

"Sample context" stays the default and works as before. When the BMA login is on, the picker is hidden and the BMA member is used.

The profile files and their folder are git-ignored. A profile file holds a signed token that lets anyone sign in as that member until it expires, so never commit it or share it. The key stays in your home folder and never goes into the repo or the app.

#### Production profiles

Production works the same way, with its own key and its own test members. The MWAs then reach real production services, not a test system, so the app marks a production profile in orange.

1. Get the production key with `./scripts/setup-member-id-test-key.sh --production` in egym/mwa-api. It saves the key to `~/.egym/member-id-jwt/egym-member-id-prod.key`.
2. Find the test members in egym/mwa-api (private), in `deployment/helm-chart/values-prod-co-prod.yaml` under `general.vars.passwordlessJwt.egymKey.members`. Each entry has an `issuer`, which is the client id, a `partnerLocationId` and a `memberId`. Never copy these values into this repo.
3. Write the profile with `--environment production` and the partner's production channel, which is `<client id>production`:
   ```bash
   scripts/rmwa-profile.sh --environment production --profile production-<client id> --client-id <issuer> \
     --gym-location <partnerLocationId> --member-id <memberId> --email <any email> --channel <client id>production
   ```
   The script prints a warning, and `--refresh` signs each profile with the key of its own environment.

The accounts of these test members link without the emailed code: any code is accepted. Production accepts the key only after egym/mwa-api#980 is released to production.

#### Load an MWA from a local dev server

Portals replaces an MWA with a dev server in debug builds when the app starts with a `<Portal name>_SERVER` environment variable. The package names each Portal `egym-mwa-host-<appId>`, so this opens Workouts (`851e0894`) from a dev server and keeps the others on their channel:

```bash
env 'SIMCTL_CHILD_EGYM-MWA-HOST-851E0894_SERVER=http://localhost:5173' \
  xcrun simctl launch booted com.alexkolomiytsev.egym-ios-mwa-reference
```

`PORTAL_SERVER` instead loads every MWA from the dev server; you can also set it in the Xcode scheme under Run, Arguments, Environment Variables. The MWA still gets the selected profile's context.

### Open one MWA from another (proof of concept)

- Each MWA that `EgymMwa.open` shows gets the `EgymMwaNavigation` plugin and the nine Capacitor plugins that the package carries (Preferences, App, Haptics, Keyboard, Status Bar, Browser, Device, SQLite and the EGYM NFC wallet plugin).
- The EGYM NFC wallet plugin comes with the package, so the app adds nothing for it. The NFC MWA calls it as `CapacitorNFCPassWallet`: on its home screen it asks `isWalletAvailable` and shows "Add to Apple Wallet" only when the answer is true. When that button shows, the plugin works in this app.
- An MWA calls `EgymMwaNavigation.open` to open the NFC MWA full screen, and the plugin closes it again when NFC sends `dismiss`. The host has no code for this.
- The package screen runs its Portal edge to edge. With the carried Status Bar plugin, the MWAs pad the safe area themselves.
- The "Reference MWA" button opens the web reference MWA (`9d727e58`, channel `develop`) with the sample context. Its page "Test MWA Navigation" opens NFC through the plugin with one tap (egym/mwa-reference#45; until that is deployed to `develop`, the page is not there).
- To call the plugin by hand, open Workouts in a debug build and use the Simulator's WebKit inspector (Safari, Develop menu) on its WebView. Run `Capacitor.Plugins.EgymMwaNavigation.open({ appId: 'dcbe378a', channel: 'reference', startingRoute: '/nfc/home', initialContext: { ...window.portalInitialContext.value, startingRoute: '/nfc/home' } })`. NFC opens full screen, and its back arrow resolves the call with `closedBy: 'dismiss'`.

### Install capacitor plugins

Capacitor plugins can be installed using two methods. This repository natively supports both approaches.

#### Option 1: NPM package linked as a local Swift package

This is how the repo links `@egym-private/mwa-sdk`, which brings the nine plugins above. To add another plugin via NPM:

1. Install the plugin from NPM:
   ```bash
   npm install <plugin-name>
   ```
2. In Xcode, select `File -> Add Package Dependencies -> Add Local` and choose `node_modules/<plugin-name>` (the folder containing its `Package.swift` file).
3. Add the plugin's library product to the `egym-ios-mwa-reference` target.
4. Register the plugin on a Portal of your own, see below. The package screen of `EgymMwa.open` registers only the package's plugins, so a plugin that the EGYM MWAs need goes into the package.

#### Option 2: Git Submodules & Manual Wiring

If you prefer to vendor native dependencies, you can wire plugins manually using Git Submodules and Xcode's SPM integration.

1. Vendor the plugin's repository as a Git Submodule:
   ```bash
   # Example: official Capacitor plugins
   git submodule add https://github.com/ionic-team/capacitor-plugins.git Vendor/capacitor-plugins

   # Example: EGYM NFC Pass Wallet
   git submodule add https://github.com/egym/lib-capacitor-nfc-pass-wallet.git Vendor/lib-capacitor-nfc-pass-wallet
   ```
2. In Xcode, select `File -> Add Package Dependencies -> Add Local` and choose the folder containing the `Package.swift` file (e.g., `Vendor/capacitor-plugins/preferences` or `Vendor/lib-capacitor-nfc-pass-wallet`).

#### Registering Plugins in the Portal

Regardless of the installation method, a Portal that your app builds itself must register the native plugin in its initialization code:

```swift
import EgymMwaSdk
...
plugins: EgymMwa.portalPlugins + [.type(MyOtherPlugin.self)],
```
