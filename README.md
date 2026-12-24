# HUNTED

**Hide. Survive. Escape.** A real-world multiplayer GPS hunting game for 4 to 15 players, built with Flutter and Supabase.

![HUNTED](branding/hunted-logo.svg)

## Download the Android app

**[Download the newest HUNTED.apk](https://github.com/alexthebest181-wq/HUNTED/releases/latest/download/HUNTED.apk)** and open it on your phone.

Or open the **Actions** tab, choose the top green run and tap **TAP HERE TO DOWNLOAD** on its page. Every push to `main` builds a new app.

The app needs a server before anyone can play. That is steps 1 to 3, about 20 minutes, once.

## 1. Create the server (Supabase, free tier works for testing)

1. Create a project at [supabase.com](https://supabase.com). Save the database password.
2. Install the [Supabase CLI](https://supabase.com/docs/guides/local-development/cli/getting-started). In this folder run, one at a time:
   ```
   supabase login
   supabase link --project-ref YOUR_PROJECT_REF
   supabase db push --remote
   supabase functions deploy --remote --use-api
   supabase config push --remote
   ```
   `YOUR_PROJECT_REF` is the code in your project's web address.
3. **Email codes (off by default).** Players sign up with an email and password and play at once. Nobody checks that the address is theirs, and "Forgot password" cannot send a code. On the free plan Supabase does not allow changing its emails, and only sends them to your own team. To turn codes on, add your own SMTP server under **Authentication > Emails > SMTP Settings**, then set `enable_confirmations = true` and remove the `#` before the template lines in `supabase/config.toml` and run `supabase config push --remote` again.
4. Optional check: `deno run --allow-net --allow-env --allow-read supabase/tests/live_check.ts` plays the start of a match with four temporary players. The file says which values it needs.

## 2. Turn on team radio (LiveKit)

1. Create a project at [cloud.livekit.io](https://cloud.livekit.io) and create an API key.
2. Copy `supabase/.env.example` to `supabase/.env` and fill in the three LiveKit values and a long random `CRON_SECRET`.
3. Run `supabase secrets set --env-file supabase/.env`

Without this everything else works, and the radio button says radio is not set up.

## 3. Connect the app

You need two values from Supabase, **Project Settings > API**: the project URL and the **publishable** (anon) key. Never use the secret or service-role key.

Builds from this repository already connect to the HUNTED server set in `.github/workflows/build.yml`. To use another one:

- **Best:** in GitHub, open **Settings > Secrets and variables > Actions > Variables** and add `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`. Run the workflow again. Every new APK then connects by itself.
- **Quick:** type them into the app the first time it opens, on each phone.

## 4. Optional: your own signing key

Android only updates an app signed with the same key. GitHub keeps one for you between builds, but drops it after 7 days without a build. Then everyone must uninstall once. For a permanent key, open **Settings > Secrets and variables > Actions > Secrets** and add:

- `HUNTED_KEYSTORE_BASE64`: the keystore file as base64 text
- `HUNTED_KEYSTORE_PASSWORD`: its password

Create a key once and keep a backup, because it cannot be replaced:

```
keytool -genkeypair -v -keystore hunted.jks -alias hunted -keyalg RSA -keysize 2048 -validity 10000
```

Switching to your own key also needs one uninstall. Do it before you give the app to many people.

## 5. Optional: delete match photos on schedule

Photos are private and unusable after a match. To delete the files too, open **Integrations > Cron** in Supabase and add an hourly job that calls the `cleanup-photos` function with the header `x-cron-secret` set to your `CRON_SECRET`.

## Play a first match

1. Everyone installs the app, signs up and accepts the safety rules.
2. One player creates a party. The others scan the QR code and press Ready.
3. The host picks the area, checks each safe spot, and starts.

Play in a public place away from traffic.

## Developing

| Folder | What is in it |
|---|---|
| `app/lib/core` | Theme, logo, languages, settings, configuration |
| `app/lib/services` | Server API, GPS, radio, Bluetooth, sound, alerts |
| `app/lib/state` | The live match controller |
| `app/lib/map` | The only file that knows the map library |
| `app/lib/puzzles`, `app/lib/screens` | Objectives and screens |
| `supabase/migrations` | Database, balance values, all game rules |
| `supabase/functions` | Radio tokens, safe spots, routes, photo cleanup |
| `supabase/tests` | Rule tests on a real Postgres |

Run the app (use a second Supabase project for development):

```
cd app
flutter run --dart-define SUPABASE_URL=... --dart-define SUPABASE_PUBLISHABLE_KEY=...
```

Tests: `flutter test test/` in `app`, `deno test tests/` in `supabase/functions`, and `supabase/tests/run.ps1` with a local Postgres 17 that trusts local connections.

**iOS** needs a Mac with Xcode and an Apple developer account: run `flutter build ipa` in `app` after choosing your team in `ios/Runner.xcworkspace`. Permissions, icons and background modes are already set, but it has never been built.

**Balance:** every number (prices, timers, distances, XP) is in the `game.config`, `game.items` and `game.roles` tables. Example, in the Supabase SQL editor:

```sql
update game.config set value = '8' where key = 'need_total';
```

See [STATUS.md](STATUS.md) for what is tested, what is not, and known limits.
