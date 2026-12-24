import { bankItem, type Handler } from "../_shared/serve.ts";
import { cents, needsSignIn, PlaidError } from "../_shared/plaid.ts";

const stream = (s: any) => ({
  name: s.merchant_name || s.description,
  account_id: s.account_id,
  frequency: s.frequency,
  status: s.status,
  active: s.is_active,
  last_amount: cents(Math.abs(s.last_amount?.amount ?? 0)),
  average_amount: cents(Math.abs(s.average_amount?.amount ?? 0)),
  last_day: s.last_date,
  next_day: s.predicted_next_date ?? null,
  transaction_ids: s.transaction_ids ?? [],
});

/** One bank's recurring streams. This Plaid product needs separate access, so it may not be available. */
export const recurring: Handler = async (c) => {
  const { item } = await bankItem(c);
  try {
    const r = await c.plaid("/transactions/recurring/get", { access_token: item.access_token });
    return { available: true, inflow: r.inflow_streams.map(stream), outflow: r.outflow_streams.map(stream) };
  } catch (e) {
    if (e instanceof PlaidError && !needsSignIn(e)) return { available: false, inflow: [], outflow: [] };
    throw e;
  }
};
