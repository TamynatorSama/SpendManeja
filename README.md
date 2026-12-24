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
| `PLAID_SECRET` | Supabase function secrets only |
| `SUPABASE_URL` | The app |
| `SUPABASE_PUBLISHABLE_KEY` | The app |

`SUPABASE_SECRET_KEY`, `SUPABASE_JWKS_URL` and `SUPABASE_DATABASE_PASSWORD` may also be in `.env`. Nothing in this repo uses them.

One more function secret, `PLAID_ENV`, is `sandbox` or `production`. Without it, the functions use Sandbox.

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
   npx supabase db push
   ```

4. Set the Plaid secrets. Send only the Plaid lines (PowerShell):

   ```
   Select-String '^PLAID_' .env | ForEach-Object Line | Set-Content supabase/functions/.env.plaid
   npx supabase secrets set --env-file supabase/functions/.env.plaid
   npx supabase secrets set PLAID_ENV=sandbox
   ```

5. Deploy the functions:

   ```
   npx supabase functions deploy
   ```

6. In the Dashboard, open Authentication, Users, Add user, and create your user. Then turn off new sign-ups under Authentication, Sign In / Providers.
7. In the Plaid Dashboard, add `com.tamynator.spendmaneja` under Allowed Android package names.

To run the functions locally: `npx supabase functions serve --env-file supabase/functions/.env.plaid`.

## Tests

```
flutter analyze
flutter test
cd supabase/functions && deno task test
```

The Deno tests need no network or Supabase project. They mock Plaid, and run the migrations on an
in-process Postgres to check the access rules.
