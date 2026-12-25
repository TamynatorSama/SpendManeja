import { assert, assertEquals, assertFalse } from "@std/assert";
import type { Db, Item, Row } from "../_shared/db.ts";
import { type Plaid, plaidClient, PlaidError } from "../_shared/plaid.ts";
import { handle, type Handler } from "../_shared/serve.ts";
import { banks } from "../banks/handler.ts";
import { exchange } from "../exchange/handler.ts";
import { linkToken } from "../link-token/handler.ts";
import { recurring } from "../recurring/handler.ts";
import { MAX_PAGES, sync } from "../sync/handler.ts";

class FakeDb implements Db {
  items = new Map<string, Item & { user: string }>([
    ["bank-1", { user: "me", access_token: "access-1", cursor: null, page_cursor: null }],
  ]);
  bankRows: Record<string, Row> = {
    "bank-1": { id: "bank-1", name: "Chase", status: "ok", synced_at: null, access_token: "access-1" },
  };
  tables: Record<string, Map<string, Row>> = { accounts: new Map(), transactions: new Map(), liabilities: new Map() };
  saveFailures = 0;

  userId = (token: string) => Promise.resolve(token === "good" ? "me" : null);
  banks = () => Promise.resolve(Object.values(this.bankRows));
  saveItem = (user: string, name: string, _itemId: string, access_token: string) => {
    if (this.saveFailures-- > 0) return Promise.reject(new Error("Database: down"));
    this.items.set("bank-2", { user, access_token, cursor: null, page_cursor: null });
    this.bankRows["bank-2"] = { id: "bank-2", name, status: "ok", synced_at: null };
    return Promise.resolve("bank-2");
  };
  item = (user: string, bank: string) => {
    const i = this.items.get(bank);
    return Promise.resolve(i?.user === user ? i : null);
  };
  saveCursor = (_user: string, bank: string, cursor: string | null, page_cursor: string | null) => {
    this.items.set(bank, { ...this.items.get(bank)!, cursor, page_cursor });
    return Promise.resolve();
  };
  setBank = (_user: string, bank: string, fields: Row) => {
    Object.assign(this.bankRows[bank], fields);
    return Promise.resolve();
  };
  accountIds = () => Promise.resolve([...this.tables.accounts.keys()]);
  upsert = (table: string, rows: Row[]) => {
    for (const r of rows) {
      const key = (r.id ?? r.account_id) as string;
      this.tables[table].set(key, { ...this.tables[table].get(key), ...r });
    }
    return Promise.resolve();
  };
  deleteTransactions = (_user: string, ids: string[]) => {
    ids.forEach((id) => this.tables.transactions.delete(id));
    return Promise.resolve();
  };
}

type Call = { path: string; body: any };

/** Plaid with canned answers. A queue is used up in order; the last answer repeats. */
function fakePlaid(answers: Record<string, unknown[]>): { plaid: Plaid; calls: Call[] } {
  const calls: Call[] = [];
  const plaid: Plaid = (path, body) => {
    calls.push({ path, body });
    const queue = answers[path];
    if (!queue) return Promise.reject(new PlaidError("PRODUCTS_NOT_SUPPORTED"));
    const next = queue.length > 1 ? queue.shift() : queue[0];
    return next instanceof Error ? Promise.reject(next) : Promise.resolve(next);
  };
  return { plaid, calls };
}

async function call(handler: Handler, db: FakeDb, plaid: Plaid, body: unknown = {}, token = "good") {
  const request = new Request("http://localhost/", {
    method: "POST",
    headers: token ? { Authorization: `Bearer ${token}` } : {},
    body: JSON.stringify(body),
  });
  const response = await handle(request, handler, { db, plaid });
  return { status: response.status, json: await response.json() };
}

const accounts = {
  accounts: [
    { account_id: "chk", name: "Checking", mask: "0000", type: "depository", subtype: "checking", balances: { current: 110, available: 100.1 } },
    { account_id: "sav", name: "Saving", mask: "1111", type: "depository", subtype: "savings", balances: { current: 210, available: 200 } },
    { account_id: "card", name: "Card", mask: "3333", type: "credit", subtype: "credit card", balances: { current: 410, available: null } },
    { account_id: "ira", name: "IRA", mask: "5555", type: "investment", subtype: "ira", balances: { current: 1, available: null } },
  ],
};
const tx = (id: string, amount: number, more: Row = {}) => ({
  transaction_id: id,
  account_id: "chk",
  amount,
  date: "2026-12-22",
  authorized_date: "2026-12-21",
  name: "KROGER 123",
  merchant_name: "Kroger",
  pending: false,
  pending_transaction_id: null,
  personal_finance_category: { primary: "FOOD_AND_DRINK", detailed: "FOOD_AND_DRINK_GROCERIES" },
  ...more,
});
const page = (more: Row) => ({ added: [], modified: [], removed: [], has_more: false, next_cursor: "c-end", transactions_update_status: "HISTORICAL_UPDATE_COMPLETE", ...more });

Deno.test("Link token for a new bank asks for the right products and history", async () => {
  const { plaid, calls } = fakePlaid({ "/link/token/create": [{ link_token: "link-1", request_id: "x" }] });
  const r = await call(linkToken, new FakeDb(), plaid);
  assertEquals(r, { status: 200, json: { link_token: "link-1" } });
  const body = calls[0].body;
  assertEquals(body.products, ["transactions"]);
  assertEquals(body.optional_products, ["liabilities"]);
  assertEquals(body.transactions, { days_requested: 730 });
  assertEquals(body.country_codes, ["US"]);
  assertEquals(body.android_package_name, "com.tamynator.spendmaneja");
  assertFalse("redirect_uri" in body);
  assertFalse("access_token" in body);
});

Deno.test("Link token in update mode uses the bank's token and no products", async () => {
  const { plaid, calls } = fakePlaid({ "/link/token/create": [{ link_token: "link-2" }] });
  await call(linkToken, new FakeDb(), plaid, { bank_id: "bank-1" });
  assertEquals(calls[0].body.access_token, "access-1");
  assertFalse("products" in calls[0].body);
  assertFalse("transactions" in calls[0].body);
});

Deno.test("exchange saves the token, retries, and never returns it", async () => {
  const db = new FakeDb();
  db.saveFailures = 2;
  const { plaid, calls } = fakePlaid({ "/item/public_token/exchange": [{ access_token: "access-2", item_id: "item-2" }] });
  const r = await call(exchange, db, plaid, { public_token: "public-1", name: "Regions" });
  assertEquals(r, { status: 200, json: { bank_id: "bank-2" } });
  assertEquals(db.items.get("bank-2")!.access_token, "access-2");
  assertEquals(calls.length, 1);
  assertEquals((await call(exchange, db, plaid, {})).status, 400);
});

Deno.test("sync pages through everything and saves cents, dates and accounts", async () => {
  const db = new FakeDb();
  const { plaid, calls } = fakePlaid({
    "/accounts/get": [accounts],
    "/transactions/sync": [
      page({ added: [tx("a", 46.18), tx("b", -400)], has_more: true, next_cursor: "c-1" }),
      page({ added: [tx("c", 0.29, { authorized_date: null })], modified: [tx("a", 46.2)] }),
    ],
    "/liabilities/get": [{
      liabilities: {
        credit: [{
          account_id: "card",
          aprs: [{ apr_type: "cash_apr", apr_percentage: 29 }, { apr_type: "purchase_apr", apr_percentage: 24.99 }],
          minimum_payment_amount: 75,
          next_payment_due_date: "2026-12-24",
        }],
        student: null,
        mortgage: null,
      },
    }],
  });
  const r = await call(sync, db, plaid, { bank_id: "bank-1" });
  assertEquals(r.json, { more: false, ready: true, needs_sign_in: false });
  const txns = db.tables.transactions;
  assertEquals(txns.get("a")!.amount, 4620);
  assertEquals(txns.get("a")!.day, "2026-12-21");
  assertEquals(txns.get("b")!.amount, -40000);
  assertEquals(txns.get("c")!.amount, 29);
  assertEquals(txns.get("c")!.day, "2026-12-22");
  assertEquals(db.tables.accounts.get("chk")!.in_budget, true);
  assertEquals(db.tables.accounts.get("sav")!.in_budget, false);
  assertEquals(db.tables.accounts.get("card")!.kind, "card");
  assertFalse(db.tables.accounts.has("ira"));
  assertEquals(db.tables.liabilities.get("card"), {
    account_id: "card",
    user_id: "me",
    bank_id: "bank-1",
    apr_bps: 2499,
    min_payment: 7500,
    next_due: "2026-12-24",
  });
  assertEquals(db.items.get("bank-1")!.cursor, "c-end");
  assertEquals(calls.filter((c) => c.path === "/transactions/sync").map((c) => c.body.cursor), [undefined, "c-1"]);
  assert(db.bankRows["bank-1"].synced_at);
  // My choice of budget accounts survives the next sync.
  db.tables.accounts.get("chk")!.in_budget = false;
  await call(sync, db, plaid, { bank_id: "bank-1" });
  assertEquals(db.tables.accounts.get("chk")!.in_budget, false);
});

Deno.test("sync stops after a few pages and continues on the next call", async () => {
  const db = new FakeDb();
  let n = 0;
  const calls: Call[] = [];
  const plaid: Plaid = (path, body) => {
    calls.push({ path, body });
    if (path === "/accounts/get") return Promise.resolve(accounts);
    if (path !== "/transactions/sync") return Promise.reject(new PlaidError("NO_LIABILITY_ACCOUNTS"));
    n++;
    return Promise.resolve(page({ added: [tx(`t${n}`, n)], has_more: n < MAX_PAGES + 2, next_cursor: `c-${n}` }));
  };
  assertEquals((await call(sync, db, plaid, { bank_id: "bank-1" })).json.more, true);
  assertEquals(db.items.get("bank-1")!.cursor, null);
  assertEquals(db.items.get("bank-1")!.page_cursor, `c-${MAX_PAGES}`);
  assertEquals((await call(sync, db, plaid, { bank_id: "bank-1" })).json.more, false);
  assertEquals(db.tables.transactions.size, MAX_PAGES + 2);
  assertEquals(db.items.get("bank-1")!.cursor, `c-${MAX_PAGES + 2}`);
  assertEquals(db.items.get("bank-1")!.page_cursor, null);
  assertEquals(calls.filter((c) => c.path === "/accounts/get").length, 1);
});

Deno.test("sync restarts from the saved cursor when data changes between pages", async () => {
  const db = new FakeDb();
  db.items.get("bank-1")!.cursor = "saved";
  const { plaid, calls } = fakePlaid({
    "/accounts/get": [accounts],
    "/transactions/sync": [
      page({ added: [tx("a", 1)], has_more: true, next_cursor: "c-1" }),
      new PlaidError("TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION"),
      page({ added: [tx("a", 2), tx("b", 3)] }),
    ],
  });
  const r = await call(sync, db, plaid, { bank_id: "bank-1" });
  assertEquals(r.json.more, false);
  assertEquals(calls.filter((c) => c.path === "/transactions/sync").map((c) => c.body.cursor), ["saved", "c-1", "saved"]);
  assertEquals(db.tables.transactions.get("a")!.amount, 200);
  assertEquals(db.tables.transactions.size, 2);
});

Deno.test("sync removes transactions, and keeps the link from posted to pending", async () => {
  const db = new FakeDb();
  const { plaid } = fakePlaid({
    "/accounts/get": [accounts],
    "/transactions/sync": [
      page({ added: [tx("p", 12.34, { pending: true })] }),
      page({ added: [tx("q", 14.34, { pending_transaction_id: "p" })], removed: [{ transaction_id: "p" }] }),
    ],
  });
  await call(sync, db, plaid, { bank_id: "bank-1" });
  assertEquals(db.tables.transactions.get("p")!.pending, true);
  await call(sync, db, plaid, { bank_id: "bank-1" });
  assertFalse(db.tables.transactions.has("p"));
  assertEquals(db.tables.transactions.get("q")!.pending_id, "p");
});

Deno.test("sync marks a bank that needs signing in, and clears it afterwards", async () => {
  const db = new FakeDb();
  const { plaid } = fakePlaid({
    "/accounts/get": [new PlaidError("ITEM_LOGIN_REQUIRED"), accounts],
    "/transactions/sync": [page({})],
  });
  const r = await call(sync, db, plaid, { bank_id: "bank-1" });
  assertEquals(r, { status: 200, json: { more: false, ready: false, needs_sign_in: true } });
  assertEquals(db.bankRows["bank-1"].status, "needs_sign_in");
  await call(sync, db, plaid, { bank_id: "bank-1" });
  assertEquals(db.bankRows["bank-1"].status, "ok");
});

Deno.test("recurring streams, and a clear answer when they aren't available", async () => {
  const stream = {
    account_id: "chk",
    merchant_name: "Netflix",
    description: "NETFLIX.COM",
    frequency: "MONTHLY",
    status: "MATURE",
    is_active: true,
    last_amount: { amount: 18 },
    average_amount: { amount: 17.5 },
    last_date: "2026-11-23",
    predicted_next_date: "2026-12-23",
    transaction_ids: ["a"],
  };
  const ok = fakePlaid({ "/transactions/recurring/get": [{ inflow_streams: [], outflow_streams: [stream] }] });
  const r = await call(recurring, new FakeDb(), ok.plaid, { bank_id: "bank-1" });
  assertEquals(r.json.available, true);
  assertEquals(r.json.outflow[0].average_amount, 1750);
  const none = fakePlaid({ "/transactions/recurring/get": [new PlaidError("INVALID_PRODUCT")] });
  const n = await call(recurring, new FakeDb(), none.plaid, { bank_id: "bank-1" });
  assertEquals(n, { status: 200, json: { available: false, inflow: [], outflow: [] } });
});

Deno.test("banks never include a token", async () => {
  const r = await call(banks, new FakeDb(), fakePlaid({}).plaid);
  assertEquals(r.json, { banks: [{ id: "bank-1", name: "Chase", status: "ok", synced_at: null }] });
});

Deno.test("every function rejects callers who aren't signed in, before calling Plaid", async () => {
  for (const handler of [linkToken, exchange, sync, recurring, banks]) {
    for (const token of ["", "bad"]) {
      const { plaid, calls } = fakePlaid({});
      const r = await call(handler, new FakeDb(), plaid, { bank_id: "bank-1" }, token);
      assertEquals(r, { status: 401, json: { error: "NOT_SIGNED_IN" } });
      assertEquals(calls.length, 0);
    }
  }
});

Deno.test("another user's bank is not found", async () => {
  const db = new FakeDb();
  db.items.get("bank-1")!.user = "someone-else";
  assertEquals((await call(sync, db, fakePlaid({}).plaid, { bank_id: "bank-1" })).status, 404);
});

Deno.test("the Plaid client picks the environment and keeps failures short", async () => {
  const env: Record<string, string> = { PLAID_client_ID: "id", PLAID_SANDBOX_SECRET: "hush", PLAID_PRODUCTION_SECRET: "hush-live" };
  const urls: string[] = [];
  const http = ((url: string, init: RequestInit) => {
    urls.push(`${url} ${(init.headers as Record<string, string>)["PLAID-SECRET"]}`);
    return Promise.resolve(new Response(JSON.stringify({ error_code: "INVALID_FIELD", error_message: "hush" }), { status: 400 }));
  }) as unknown as typeof fetch;
  for (const mode of [undefined, "production"]) {
    if (mode) env.PLAID_ENV = mode;
    const e = await plaidClient((n) => env[n], http)("/x", {}).catch((e) => e);
    assertEquals(e.message, "Plaid: INVALID_FIELD");
  }
  assertEquals(urls, ["https://sandbox.plaid.com/x hush", "https://production.plaid.com/x hush-live"]);
});
