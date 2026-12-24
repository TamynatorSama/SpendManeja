import type { Handler } from "../_shared/serve.ts";

/** My banks with their status and last sync, never their tokens. */
export const banks: Handler = async ({ user, db }) => ({
  banks: (await db.banks(user)).map(({ id, name, status, synced_at }) => ({ id, name, status, synced_at })),
});
