import { assertEquals, assertRejects } from "@std/assert";
import { PGlite } from "@electric-sql/pglite";

const me = "00000000-0000-0000-0000-000000000001", other = "00000000-0000-0000-0000-000000000002";

/** The migrations on a real Postgres, with the parts Supabase provides. */
async function database() {
  const db = new PGlite();
  await db.exec(`
    create role anon; create role authenticated; create role service_role bypassrls;
    create schema auth;
    create table auth.users (id uuid primary key);
    create function auth.uid() returns uuid language sql stable as
      $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
    grant usage on schema auth, public to anon, authenticated, service_role;
    grant execute on function auth.uid() to anon, authenticated, service_role;
    insert into auth.users values ('${me}'), ('${other}');
  `);
  const dir = new URL("../../migrations/", import.meta.url);
  for (const name of [...Deno.readDirSync(dir)].map((f) => f.name).sort()) await db.exec(await Deno.readTextFile(new URL(name, dir)));
  return db;
}

async function as(db: PGlite, role: string, user: string) {
  await db.exec(`reset role; select set_config('request.jwt.claim.sub', '${user}', false); set role ${role};`);
}

Deno.test("a signed-in user only sees and changes their own rows, and no tokens", async () => {
  const db = await database();
  const count = async (sql: string) => (await db.query(sql)).rows.length;

  await as(db, "service_role", "");
  const banks: Record<string, string> = {};
  for (const user of [me, other]) {
    const r = await db.query<{ id: string }>("select public.plaid_save_item($1, 'Chase', $2, 'secret-token') as id", [user, `item-${user}`]);
    banks[user] = r.rows[0].id;
    await db.query("insert into accounts (id, user_id, bank_id, name, kind) values ($1, $2, $3, 'Checking', 'checking')", [`acc-${user}`, user, banks[user]]);
    await db.query("insert into transactions (id, user_id, bank_id, account_id, amount, day, name) values ($1, $2, $3, 'a', 100, '2026-12-21', 'x')", [`t-${user}`, user, banks[user]]);
    await db.query("insert into liabilities (account_id, user_id, bank_id) values ($1, $2, $3)", [`acc-${user}`, user, banks[user]]);
  }
  await as(db, "authenticated", other);
  await db.exec("insert into expenses (id, name, type, amount, due_day, from_day) values ('rent', 'Rent', 'Rent', 100, 1, '2026-12-01')");
  await db.exec("insert into settings (starting_mine) values (5)");

  await as(db, "authenticated", me);
  await db.exec("insert into expenses (id, name, type, amount, due_day, from_day) values ('rent', 'Rent', 'Rent', 200, 1, '2026-12-01')");

  // Reading: every table shows at most my own rows.
  await db.exec("reset role");
  const tables = (await db.query<{ tablename: string }>("select tablename from pg_tables where schemaname = 'public'")).rows.map((r) => r.tablename);
  const unprotected = await db.query("select relname from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname in ('public', 'private') and relkind = 'r' and not relrowsecurity");
  assertEquals(unprotected.rows, []);
  await as(db, "authenticated", me);
  for (const t of tables) assertEquals(await count(`select 1 from public.${t} where user_id <> '${me}'`), 0, t);
  for (const t of ["banks", "accounts", "transactions", "liabilities", "expenses"]) assertEquals(await count(`select 1 from public.${t}`), 1, t);

  // Changing: other people's rows stay untouched, and rows can't be given away.
  await db.exec(`update expenses set amount = 1 where user_id = '${other}'; delete from expenses where user_id = '${other}';`);
  await db.exec(`update accounts set in_budget = true;`);
  await assertRejects(() => db.exec(`insert into goals (user_id, id, name, target) values ('${other}', 'g', 'x', 1)`));
  await assertRejects(() => db.exec(`update expenses set user_id = '${other}'`));
  // Plaid data is read-only for the app, apart from the budget choice.
  await assertRejects(() => db.exec("update accounts set balance = 1"));
  await assertRejects(() => db.exec("delete from transactions"));
  await assertRejects(() => db.exec("update banks set status = 'ok'"));

  // Tokens: neither the table nor the functions that read it.
  await assertRejects(() => db.exec("select access_token from private.plaid_items"));
  await assertRejects(() => db.exec(`select * from public.plaid_get_item('${me}', '${banks[me]}')`));
  await assertRejects(() => db.exec(`select public.plaid_save_cursor('${me}', '${banks[me]}', 'x', null)`));
  await as(db, "anon", "");
  for (const t of tables) await assertRejects(() => db.exec(`select 1 from public.${t}`));
  await assertRejects(() => db.exec("select access_token from private.plaid_items"));

  await db.exec("reset role");
  assertEquals((await db.query("select amount::int from expenses order by amount")).rows, [{ amount: 100 }, { amount: 200 }]);
  assertEquals((await db.query("select in_budget from accounts order by id")).rows, [{ in_budget: true }, { in_budget: false }]);
  await as(db, "service_role", "");
  const token = await db.query<{ access_token: string }>("select access_token from public.plaid_get_item($1, $2)", [me, banks[me]]);
  assertEquals(token.rows[0].access_token, "secret-token");
  assertEquals((await db.query("select * from public.plaid_get_item($1, $2)", [me, banks[other]])).rows.length, 0);
  await db.close();
});
