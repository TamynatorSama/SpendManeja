# SpendManeja

A personal budgeting app for Android that answers one question: **how much can I safely spend today?**

It reads your accounts through [Plaid](https://plaid.com), holds back your bills, debt payments and savings, and splits what's left over the days that remain. It only reads from your banks. Nothing in it moves money.

<p>
  <img src="docs/screenshots/home.png" width="24%" alt="Home: what you can spend today, with a chart of the last seven days">
  <img src="docs/screenshots/plan.png" width="24%" alt="Plan: how the daily number is worked out">
  <img src="docs/screenshots/goals.png" width="24%" alt="Goals: savings goals and their progress">
  <img src="docs/screenshots/debt.png" width="24%" alt="Debt: what you owe and what's due">
</p>

*Screenshots show the built-in demo data.*

## What it does

- Shows a daily, weekly and monthly amount you can spend.
- Asks how much of each deposit is yours, and holds the rest back.
- Finds subscriptions, bills and your paycheck in up to two years of history.
- Tracks savings goals, cards, loans and debts your bank doesn't know about.
- Syncs in the background and notifies you about deposits, payments due and cancelled subscriptions that charge you again.

It's built for one person. You run your own copy, with your own Supabase project and Plaid account. There is no shared server and no sign-up.

## How it works

```
Android app (Flutter)  <->  Supabase (sign-in, database, Edge Functions)  <->  Plaid  <->  your banks
```

- The Plaid keys and bank access tokens stay in Supabase, where only the Edge Functions can read them.
- The app gets only the Supabase URL and publishable key. Row level security limits each table to the signed-in user.

## Try it without any accounts

You need:

- [Flutter](https://docs.flutter.dev/get-started/install) 3.44 or newer, and the Android SDK. `flutter doctor` tells you what's missing.
- An Android phone with USB debugging on, or an emulator. Android 8 or newer.

```
git clone <this repo's URL> spendmaneja
cd spendmaneja
flutter pub get
flutter run
```

Without a Supabase project, a debug build opens on made-up demo data.

## Set it up with your own accounts

You also need [Node.js](https://nodejs.org) for the Supabase CLI (`npx supabase`, version 3 or newer), a free [Supabase](https://supabase.com) account and a [Plaid](https://dashboard.plaid.com/signup) account. Start with Plaid's Sandbox, which has fake banks, and switch to real ones when everything works.

### 1. Fill in `.env`

Create a project in the [Supabase Dashboard](https://supabase.com/dashboard). Then copy `.env.example` to `.env` and fill it in:

| Name | Where to find it | Where it's used |
|---|---|---|
| `PLAID_client_ID` | Plaid Dashboard, Developers, Keys | Supabase function secrets only |
| `PLAID_SANDBOX_SECRET` | Same page | Supabase function secrets only |
| `PLAID_PRODUCTION_SECRET` | Same page. Only needed for real banks | Supabase function secrets only |
| `SUPABASE_URL` | Supabase Dashboard, your project's API settings | The app |
| `SUPABASE_PUBLISHABLE_KEY` | Same place. Not the secret key | The app |

Spell the names exactly like this, including the lowercase `client`. **Never commit `.env`.** It's already in `.gitignore`.

### 2. Create the database

The project ref is the first part of your Supabase URL: `https://<ref>.supabase.co`.

```
npx supabase login
npx supabase link --project-ref <ref>
npx supabase db push --remote
```

### 3. Give Supabase the Plaid keys

This copies only the `PLAID_` lines to a temporary file, which is gitignored too.

macOS, Linux or Git Bash:

```bash
grep '^PLAID_' .env > supabase/functions/.env.plaid
```

Windows PowerShell:

```powershell
Select-String '^PLAID_' .env | ForEach-Object Line | Set-Content supabase/functions/.env.plaid
```

Then, on any system:

```
npx supabase secrets set --env-file supabase/functions/.env.plaid
npx supabase secrets set PLAID_ENV=sandbox
```

Delete `supabase/functions/.env.plaid` afterwards.

### 4. Deploy the functions

```
npx supabase functions deploy --use-api
```

### 5. Create your user

In the Supabase Dashboard:

1. Open Authentication, Users, Add user. Enter an email and password and confirm the user automatically.
2. Under Authentication, Sign In / Providers, turn off new sign-ups, so nobody else can make an account.

### 6. Allow the app in Plaid

In the Plaid Dashboard, under Developers, API, add `com.tamynator.spendmaneja` to the allowed Android package names. Banks that open their own sign-in page need it.

If you change the app's package name, change it in `android/app/build.gradle.kts` and `supabase/functions/link-token/handler.ts` as well, and deploy the functions again.

### 7. Run the app

```
dart run tool/defines.dart
flutter run --dart-define-from-file=dart_defines.json
```

The first command copies only the two Supabase values from `.env` to `dart_defines.json`, which is gitignored. Don't pass `.env` itself to Flutter: everything you pass ends up inside the app.

Tap Get started, sign in as the user you created, and connect any bank with username `user_good` and password `pass_good`. If Plaid asks for a code, use `1234`.

### 8. Install it for daily use

```
flutter build apk --release --dart-define-from-file=dart_defines.json
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Use the release build day to day. Debug builds start slowly, and Android can stop their background sync before it finishes.

The release build is signed with your computer's debug key. Android only updates an app signed with the same key, so build it on the same computer each time. If you have to uninstall it, your data is still in Supabase.

Don't share your own APK or `dart_defines.json`. They point to your Supabase project.

## Switch to real banks

1. In the Plaid Dashboard, get Production access and finish the steps it asks for. The free Trial plan is enough for one person. Some banks can take a day to become available. You can also ask for the Recurring Transactions product. Without it, the app finds subscriptions itself.
2. Check that `PLAID_PRODUCTION_SECRET` was in `.env` when you did step 3, then switch. You don't need a new app build:

   ```
   npx supabase secrets set PLAID_ENV=production
   ```

3. Clear the Sandbox data in the Supabase SQL Editor. **This deletes everything the app has stored, including what you entered.** Your sign-in stays.

   ```sql
   truncate public.banks, public.settings, public.txn_overrides, public.deposit_decisions, public.expenses, public.one_times,
     public.debt_plans, public.own_debts, public.item_payments, public.goals, public.goal_entries, public.adjustments,
     public.subscription_decisions, public.debt_snapshots cascade;
   ```

4. Open the app. It starts setup again. Connect your banks with your real logins.

**The Trial plan allows 10 bank links in total, and removing one doesn't free a slot.** When a bank needs you to sign in again, use "Sign in again" in the app, which doesn't use a slot. Adding the same bank again does.

## If something goes wrong

- **The bank login is refused.** In Sandbox only `user_good` / `pass_good` works, even on a page that looks like your bank's. In Production only your real login works.
- **A bank isn't in Plaid's list.** Search for it by name, and check that you did step 6. Banks that open their own sign-in page stay hidden without it. If Production access is new, wait a day, then check the bank's status under US OAuth institutions in the Plaid Dashboard.
- **"Missing in .env"** from `tool/defines.dart`: `SUPABASE_URL` or `SUPABASE_PUBLISHABLE_KEY` is empty or misspelled.
- **The app can't reach your data.** Supabase pauses free projects after about a week without use. Open the project in the Dashboard and choose Resume. Nothing is lost.
- **Background sync is late.** It runs about every 4 hours, but Android decides the exact time and can delay it. The app also syncs when you open it or pull down on a tab.

## Back up your data

Supabase's free plan has no backups. In the app, Settings, Export my data makes a JSON file of everything you entered. Amounts are in cents.

## Develop

| Folder | What's in it |
|---|---|
| `lib/money/` | The budget rules, in plain Dart |
| `lib/data/` | Storage, sync, notifications and demo data |
| `lib/screens/`, `lib/ui/` | Screens and shared widgets |
| `supabase/migrations/` | Tables and access rules |
| `supabase/functions/` | Edge Functions that call Plaid |

```
flutter analyze
flutter test
cd supabase/functions && deno task test
```

The last command needs [Deno](https://deno.com). The tests use a fake Plaid and need no accounts. To run the functions locally, use `npx supabase functions serve --env-file supabase/functions/.env.plaid`, which needs Docker.

Only Android is set up. The `ios/` folder is Flutter's template and hasn't been tested.

## Credits

The font is [Geist](https://vercel.com/font), under the [SIL Open Font License](assets/fonts/OFL.txt).

This app gives estimates, not financial advice. It isn't affiliated with Plaid, Supabase or any bank.
