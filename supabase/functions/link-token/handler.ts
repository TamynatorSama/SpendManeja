import { bankItem, type Handler } from "../_shared/serve.ts";

/** A Link token for a new bank, or in update mode for a bank that needs signing in again. */
export const linkToken: Handler = async (c) => {
  const common = {
    client_name: "SpendManeja",
    language: "en",
    country_codes: ["US"],
    user: { client_user_id: c.user },
    android_package_name: "com.tamynator.spendmaneja",
  };
  const request = c.body.bank_id
    ? { ...common, access_token: (await bankItem(c)).item.access_token }
    // days_requested can't be changed once a bank is linked.
    : { ...common, products: ["transactions"], optional_products: ["liabilities"], transactions: { days_requested: 730 } };
  const { link_token } = await c.plaid("/link/token/create", request);
  return { link_token };
};
