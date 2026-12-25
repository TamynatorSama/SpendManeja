# SpendManeja

A personal Android app that answers one question: how much can I safely spend today?

It's a Flutter app plus a small Supabase project. Supabase keeps the Plaid keys and bank
connections, calls Plaid from Edge Functions and stores the data. The app only reads from banks.
Nothing in it moves money.

## Keys

Put these in `.env` at the repo root. It's gitignored. Never commit it.

| Name | Where it goes |
|---|---|
| `PLAID_client_ID` | Supabase function secrets only |
| `PLAID_SANDBOX_SECRET` | Supabase function secrets only |
| `PLAID_PRODUCTION_SECRET` | Supabase function secrets only |
| `SUPABASE_URL` | The app |
| `SUPABASE_PUBLISHABLE_KEY` | The app |

`SUPABASE_SECRET_KEY`, `SUPABASE_JWKS_URL` and `SUPABASE_DATABASE_PASSWORD` may also be in `.env`. Nothing in this repo uses them.

One more function secret, `PLAID_ENV`, is `sandbox` or `production`. It decides which of the two secrets is used. Without it, the functions use Sandbox.

## Set up Supabase

You need the [Supabase CLI](https://supabase.com/docs/guides/cli). `npx supabase` works without installing it.

1. Create a free project at [supabase.com](https://supabase.com/dashboard), and put its URL and publishable key in `.env`.
2. Log in and link this folder to the project. The project ref is the first part of its URL.

   ```
   npx supabase login
   npx supabase link --project-ref <ref>
   ```

3. Create the tables and access rules:

   ```
   npx supabase db push --remote
   ```

4. Set the Plaid secrets. Send only the Plaid lines (PowerShell):

   ```
   Select-String '^PLAID_' .env | ForEach-Object Line | Set-Content supabase/functions/.env.plaid
   npx supabase secrets set --env-file supabase/functions/.env.plaid
   npx supabase secrets set PLAID_ENV=sandbox
   ```

5. Deploy the functions:

   ```
   npx supabase functions deploy --use-api
   ```

6. In the Dashboard, open Authentication, Users, Add user, and create your user. Then turn off new sign-ups under Authentication, Sign In / Providers.
7. In the Plaid Dashboard, add `com.tamynator.spendmaneja` under Allowed Android package names.

To run the functions locally: `npx supabase functions serve --env-file supabase/functions/.env.plaid`.

## Run the app

You need Flutter 3.44 or newer and an Android phone or emulator with Android 8 or newer.

```
dart run tool/defines.dart
flutter run --dart-define-from-file=dart_defines.json
```

The first command copies only `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` from `.env` to `dart_defines.json`, which is gitignored. Never pass `.env` itself to Flutter: everything passed ends up inside the app.

Debug builds can also show demo data, with no Supabase project: run plain `flutter run`, or tap "Use demo data" on the first screen.

To install it for real:

```
flutter build apk --release --dart-define-from-file=dart_defines.json
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

The release build is signed with this computer's debug key. Android only updates an app signed with the same key, so build it on the same computer each time. Nothing is lost if you have to uninstall it: your data is in Supabase.

## Try it with Sandbox

With `PLAID_ENV=sandbox`, link any bank and sign in with `user_good` / `pass_good`. The banks and their transactions are made up.

## Switch to real banks

1. In the Plaid Dashboard, get access to Production (the free Trial plan is enough for one person) and finish its compliance steps. Ask for the Recurring Transactions product too. Without it, the app finds subscriptions itself.
2. Switch the environment. Both secrets are already in Supabase from setup, and no new app build is needed:

   ```
   npx supabase secrets set PLAID_ENV=production
   ```

3. Sandbox banks stop working then. Before linking real ones, clear the Sandbox data in the Supabase SQL Editor. This deletes everything the app has stored, including what you entered, but keeps your sign-in:

   ```sql
   truncate public.banks, public.settings, public.txn_overrides, public.deposit_decisions, public.expenses, public.one_times,
     public.debt_plans, public.own_debts, public.item_payments, public.goals, public.goal_entries, public.adjustments,
     public.subscription_decisions, public.debt_snapshots cascade;
   ```

   Then open the app. It starts setup again.

**The Trial plan allows 10 bank links in total, and removing one doesn't free a slot.** When a bank needs you to sign in again, use "Sign in again" in the app. It doesn't use a slot. Adding the same bank again does.

## Good to know

- **Background sync** runs about every 4 hours. Android decides the exact time, and can delay it a lot when the battery is low or the app is rarely opened. The app also syncs when you open it, pull down on a tab, or tap Sync now in Settings.
- **Export:** Settings, Export my data makes a JSON file of everything you entered. Amounts are in cents. Supabase's free plan has no backups, so keep a copy now and then.
- **Paused project:** Supabase pauses free projects after about a week without use. The app then says it can't reach your data. Open the project in the [Supabase Dashboard](https://supabase.com/dashboard) and choose Resume. Nothing is lost.

## Tests

```
flutter analyze
flutter test
cd supabase/functions && deno task test
```

The Deno tests need no network or Supabase project. They mock Plaid, and run the migrations on an
in-process Postgres to check the access rules.
