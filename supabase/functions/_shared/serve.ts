import { type Db, supabaseDb } from "./db.ts";
import { needsSignIn, type Plaid, plaidClient, PlaidError } from "./plaid.ts";

export type Context = { user: string; body: Record<string, any>; db: Db; plaid: Plaid };
export type Handler = (c: Context) => Promise<unknown>;
export type Deps = { db: Db; plaid: Plaid };

/** A problem to report with its own status. */
export class Refused extends Error {
  constructor(readonly status: number, readonly code: string) {
    super(code);
  }
}

const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

/** Checks who is calling, runs the handler, and turns failures into short codes. */
export async function handle(request: Request, handler: Handler, deps: Deps): Promise<Response> {
  try {
    if (request.method !== "POST") throw new Refused(405, "METHOD_NOT_ALLOWED");
    const token = request.headers.get("Authorization")?.match(/^Bearer (.+)$/)?.[1];
    const user = token ? await deps.db.userId(token) : null;
    if (!user) throw new Refused(401, "NOT_SIGNED_IN");
    const body = await request.json().catch(() => ({}));
    return reply(200, await handler({ user, body: body ?? {}, ...deps }));
  } catch (e) {
    if (e instanceof Refused) return reply(e.status, { error: e.code });
    if (needsSignIn(e)) return reply(409, { error: "NEEDS_SIGN_IN" });
    if (e instanceof PlaidError) return reply(502, { error: e.code });
    return reply(500, { error: "SERVER_ERROR" });
  }
}

export function serve(handler: Handler) {
  const deps: Deps = { db: supabaseDb(), plaid: plaidClient((n) => Deno.env.get(n)) };
  Deno.serve((request) => handle(request, handler, deps));
}

/** The bank named in the request, if it's this user's. */
export async function bankItem({ user, body, db }: Context) {
  if (typeof body.bank_id !== "string") throw new Refused(400, "BANK_REQUIRED");
  const item = await db.item(user, body.bank_id);
  if (!item) throw new Refused(404, "BANK_NOT_FOUND");
  return { bank: body.bank_id as string, item };
}
