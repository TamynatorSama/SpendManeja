/** A call to Plaid that failed. Holds only the code, never the request or response. */
export class PlaidError extends Error {
  constructor(readonly code: string) {
    super(`Plaid: ${code}`);
  }
}

export type Plaid = (path: string, body: Record<string, unknown>) => Promise<any>;

/** Plaid over fetch. Keys come from the function secrets, named as in .env. */
export function plaidClient(env: (name: string) => string | undefined, http: typeof fetch = fetch): Plaid {
  return async (path, body) => {
    const host = env("PLAID_ENV") === "production" ? "production" : "sandbox";
    const id = env("PLAID_client_ID"), secret = env(host === "production" ? "PLAID_PRODUCTION_SECRET" : "PLAID_SANDBOX_SECRET");
    if (!id || !secret) throw new PlaidError("MISSING_KEYS");
    const response = await http(`https://${host}.plaid.com${path}`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "PLAID-CLIENT-ID": id, "PLAID-SECRET": secret },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(60_000),
    });
    const json = await response.json().catch(() => ({}));
    if (!response.ok) throw new PlaidError(json.error_code ?? `HTTP_${response.status}`);
    return json;
  };
}

/** Errors that only signing in to the bank again can fix. */
const signInErrors = new Set([
  "ITEM_LOGIN_REQUIRED",
  "ACCESS_NOT_GRANTED",
  "INSUFFICIENT_CREDENTIALS",
  "INVALID_CREDENTIALS",
  "INVALID_MFA",
  "INVALID_UPDATED_USERNAME",
  "ITEM_LOCKED",
  "MANUAL_VERIFICATION_REQUIRED",
  "PASSWORD_RESET_REQUIRED",
  "USER_SETUP_REQUIRED",
]);

export const needsSignIn = (e: unknown): boolean => e instanceof PlaidError && signInErrors.has(e.code);

export const cents = (amount: number): number => Math.round(amount * 100);
export const centsOrNull = (amount: number | null | undefined): number | null => amount == null ? null : cents(amount);
