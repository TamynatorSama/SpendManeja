import { type Handler, Refused } from "../_shared/serve.ts";

/** Turns Link's public token into a saved bank connection. */
export const exchange: Handler = async ({ user, body, db, plaid }) => {
  if (typeof body.public_token !== "string") throw new Refused(400, "PUBLIC_TOKEN_REQUIRED");
  const name = String(body.name ?? "").trim().slice(0, 80) || "Bank";
  const { access_token, item_id } = await plaid("/item/public_token/exchange", { public_token: body.public_token });
  // Losing this token would waste one of the few bank links, so try hard to save it.
  for (let attempt = 1;; attempt++) {
    try {
      return { bank_id: await db.saveItem(user, name, item_id, access_token) };
    } catch (e) {
      if (attempt === 3) throw e;
    }
  }
};
