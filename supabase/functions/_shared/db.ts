import { createClient } from "npm:@supabase/supabase-js@2";

export type Item = { access_token: string; cursor: string | null; page_cursor: string | null };
export type Row = Record<string, unknown>;

/** What the functions need from the database. Tests use an in-memory version. */
export interface Db {
  /** The signed-in user's id, or null. */
  userId(token: string): Promise<string | null>;
  banks(user: string): Promise<Row[]>;
  saveItem(user: string, name: string, itemId: string, accessToken: string): Promise<string>;
  item(user: string, bank: string): Promise<Item | null>;
  saveCursor(user: string, bank: string, cursor: string | null, pageCursor: string | null): Promise<void>;
  setBank(user: string, bank: string, fields: { status: string; synced_at?: string }): Promise<void>;
  accountIds(user: string, bank: string): Promise<string[]>;
  upsert(table: "accounts" | "transactions" | "liabilities", rows: Row[]): Promise<void>;
  deleteTransactions(user: string, ids: string[]): Promise<void>;
}

/** The service key, under its older or newer name. */
function serviceKey(): string {
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;
  return JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}").default ?? "";
}

export function supabaseDb(): Db {
  const client = createClient(Deno.env.get("SUPABASE_URL")!, serviceKey(), {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  async function run<T>(query: PromiseLike<{ data: T; error: { code?: string } | null }>): Promise<T> {
    const { data, error } = await query;
    // Only the code: messages can contain row values.
    if (error) throw new Error(`Database: ${error.code ?? "error"}`);
    return data;
  }
  return {
    async userId(token) {
      const { data, error } = await client.auth.getUser(token);
      return error ? null : data.user?.id ?? null;
    },
    banks: (user) =>
      run(client.from("banks").select("id, name, status, synced_at").eq("user_id", user).order("created_at")) as Promise<Row[]>,
    saveItem: (user, name, itemId, accessToken) =>
      run(client.rpc("plaid_save_item", { p_user: user, p_name: name, p_item_id: itemId, p_access_token: accessToken })),
    async item(user, bank) {
      const rows = await run(client.rpc("plaid_get_item", { p_user: user, p_bank: bank })) as Item[];
      return rows[0] ?? null;
    },
    async saveCursor(user, bank, cursor, pageCursor) {
      await run(client.rpc("plaid_save_cursor", { p_user: user, p_bank: bank, p_cursor: cursor, p_page_cursor: pageCursor }));
    },
    async setBank(user, bank, fields) {
      await run(client.from("banks").update(fields).eq("id", bank).eq("user_id", user));
    },
    async accountIds(user, bank) {
      const rows = await run(client.from("accounts").select("id").eq("bank_id", bank).eq("user_id", user)) as Row[];
      return rows.map((r) => r.id as string);
    },
    async upsert(table, rows) {
      for (let i = 0; i < rows.length; i += 500) await run(client.from(table).upsert(rows.slice(i, i + 500)));
    },
    async deleteTransactions(user, ids) {
      for (let i = 0; i < ids.length; i += 100) {
        await run(client.from("transactions").delete().eq("user_id", user).in("id", ids.slice(i, i + 100)));
      }
    },
  };
}
