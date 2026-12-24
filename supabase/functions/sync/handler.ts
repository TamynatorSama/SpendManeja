import { type Context, bankItem, type Handler } from "../_shared/serve.ts";
import { cents, centsOrNull, needsSignIn, PlaidError } from "../_shared/plaid.ts";
import type { Row } from "../_shared/db.ts";

/** Free plan: 2 seconds of CPU per call. The app calls again while there's more. */
export const MAX_PAGES = 4;
const PAGE_SIZE = 250;

const kinds: Record<string, string> = { credit: "card", loan: "loan" };

function accountKind(a: any): string | null {
  if (a.type === "depository") {
    return ["savings", "money market", "cd", "hsa"].includes(a.subtype) ? "savings" : "checking";
  }
  return kinds[a.type] ?? null;
}

function transactionRow(t: any, user: string, bank: string): Row {
  return {
    id: t.transaction_id,
    user_id: user,
    bank_id: bank,
    account_id: t.account_id,
    amount: cents(t.amount),
    day: t.authorized_date ?? t.date,
    name: t.original_description ?? t.name ?? "",
    merchant: t.merchant_name ?? t.name ?? null,
    pending: t.pending === true,
    pending_id: t.pending_transaction_id ?? null,
    primary_category: t.personal_finance_category?.primary ?? "",
    detailed_category: t.personal_finance_category?.detailed ?? "",
  };
}

async function saveAccounts({ user, db, plaid }: Context, bank: string, access_token: string): Promise<boolean> {
  const { accounts } = await plaid("/accounts/get", { access_token });
  const known = new Set(await db.accountIds(user, bank));
  const rows = accounts.filter(accountKind).map((a: any) => ({
    id: a.account_id,
    user_id: user,
    bank_id: bank,
    name: a.name ?? "Account",
    mask: a.mask ?? "",
    kind: accountKind(a),
    balance: cents(a.balances.current ?? 0),
    available: centsOrNull(a.balances.available),
  }));
  // New checking accounts start in the budget. Known ones keep my choice.
  await db.upsert("accounts", rows.filter((r: Row) => known.has(r.id as string)));
  await db.upsert(
    "accounts",
    rows.filter((r: Row) => !known.has(r.id as string)).map((r: Row) => ({ ...r, in_budget: r.kind === "checking" })),
  );
  return rows.some((r: Row) => r.kind === "card" || r.kind === "loan");
}

/** Balances, APRs and due dates. Not every bank shares them. */
async function saveLiabilities({ user, db, plaid }: Context, bank: string, access_token: string) {
  let liabilities: any;
  try {
    ({ liabilities } = await plaid("/liabilities/get", { access_token }));
  } catch (e) {
    if (e instanceof PlaidError && !needsSignIn(e)) return;
    throw e;
  }
  const percent = (p: number | null | undefined) => p == null ? null : Math.round(p * 100);
  const row = (l: any, apr: number | null | undefined, payment: number | null | undefined) => ({
    account_id: l.account_id,
    user_id: user,
    bank_id: bank,
    apr_bps: percent(apr),
    min_payment: centsOrNull(payment),
    next_due: l.next_payment_due_date ?? null,
  });
  const purchase = (l: any) => (l.aprs ?? []).find((a: any) => a.apr_type === "purchase_apr")?.apr_percentage;
  await db.upsert(
    "liabilities",
    [
      ...(liabilities.credit ?? []).map((l: any) => row(l, purchase(l), l.minimum_payment_amount)),
      ...(liabilities.line_of_credit ?? []).map((l: any) => row(l, purchase(l), l.minimum_payment_amount)),
      ...(liabilities.student ?? []).map((l: any) => row(l, l.interest_rate_percentage, l.minimum_payment_amount)),
      ...(liabilities.mortgage ?? []).map((l: any) => row(l, l.interest_rate?.percentage, l.next_monthly_payment)),
      ...(liabilities.loan ?? []).map((l: any) => row(l, l.interest_rate?.percentage, l.next_payment_amount)),
    ].filter((l) => l.account_id),
  );
}

/** Syncs one bank, a few pages at a time. */
export const sync: Handler = async (c) => {
  const { user, db, plaid } = c;
  const { bank, item: { access_token, cursor, page_cursor } } = await bankItem(c);
  try {
    let page = page_cursor ?? cursor;
    // Accounts and balances once per run, not again on every follow-up call.
    const hasDebts = page_cursor === null ? await saveAccounts(c, bank, access_token) : true;
    let more = true, ready = false, restarted = false;
    for (let pages = 0; more && pages < MAX_PAGES; pages++) {
      let r: any;
      try {
        r = await plaid("/transactions/sync", {
          access_token,
          ...(page ? { cursor: page } : {}),
          count: PAGE_SIZE,
          options: { include_original_description: true },
        });
      } catch (e) {
        const mutated = e instanceof PlaidError && e.code === "TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION";
        if (!mutated || restarted) throw e;
        // Bank data changed between pages: start over from the last finished sync.
        restarted = true;
        page = cursor;
        await db.saveCursor(user, bank, cursor, null);
        continue;
      }
      await db.deleteTransactions(user, r.removed.map((t: any) => t.transaction_id));
      await db.upsert("transactions", [...r.added, ...r.modified].map((t) => transactionRow(t, user, bank)));
      more = r.has_more;
      page = r.next_cursor || null;
      ready = r.transactions_update_status === "HISTORICAL_UPDATE_COMPLETE";
      await db.saveCursor(user, bank, more ? cursor : page, more ? page : null);
    }
    if (!more) {
      if (hasDebts) await saveLiabilities(c, bank, access_token);
      await db.setBank(user, bank, { status: "ok", synced_at: new Date().toISOString() });
    }
    return { more, ready, needs_sign_in: false };
  } catch (e) {
    if (!needsSignIn(e)) throw e;
    await db.setBank(user, bank, { status: "needs_sign_in" });
    return { more: false, ready: false, needs_sign_in: true };
  }
};
