-- SpendManeja tables. Money is integer cents. Every row belongs to one user.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- From Plaid, written only by the Edge Functions ------------------------------

create table public.banks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null,
  status text not null default 'ok' check (status in ('ok', 'needs_sign_in')),
  synced_at timestamptz,
  created_at timestamptz not null default now()
);

-- Bank connections. The Data API doesn't expose this schema, so the app can't read tokens.
create table private.plaid_items (
  bank_id uuid primary key references public.banks (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  item_id text not null unique,
  access_token text not null,
  -- Where the next sync starts, and where an unfinished one continues.
  cursor text,
  page_cursor text
);
alter table private.plaid_items enable row level security;

create table public.accounts (
  id text primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  bank_id uuid not null references public.banks (id) on delete cascade,
  name text not null,
  mask text not null default '',
  kind text not null check (kind in ('checking', 'savings', 'card', 'loan')),
  balance bigint not null default 0,
  available bigint,
  -- My choice, made in setup.
  in_budget boolean not null default false
);

create table public.transactions (
  id text primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  bank_id uuid not null references public.banks (id) on delete cascade,
  account_id text not null,
  -- Positive for money going out, like Plaid's.
  amount bigint not null,
  day date not null,
  name text not null,
  merchant text,
  pending boolean not null default false,
  pending_id text,
  primary_category text not null default '',
  detailed_category text not null default ''
);
create index transactions_by_day on public.transactions (user_id, day);

create table public.liabilities (
  account_id text primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  bank_id uuid not null references public.banks (id) on delete cascade,
  apr_bps integer,
  min_payment bigint,
  next_due date
);

-- What I enter or decide ------------------------------------------------------

create table public.settings (
  user_id uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  started_at timestamptz,
  starting_mine bigint not null default 0,
  starting_not_mine bigint not null default 0,
  baseline text[] not null default '{}',
  plan_until text not null default 'endOfMonth' check (plan_until in ('endOfMonth', 'nextPayday')),
  paycheck_name text,
  paycheck_amount bigint,
  paycheck_next date,
  paycheck_every_days integer check (paycheck_every_days > 0),
  targets jsonb not null default '{}',
  -- The difference in Check my numbers that I chose to leave.
  left_difference bigint not null default 0
);

create table public.txn_overrides (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  txn_id text not null,
  counts boolean,
  category text,
  primary key (user_id, txn_id)
);

-- Money that isn't mine is the deposit less "mine", held until "sent_on".
create table public.deposit_decisions (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  txn_id text not null,
  mine bigint not null check (mine >= 0),
  held_for text not null default '',
  sent_on date,
  primary key (user_id, txn_id)
);

create table public.expenses (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id text not null,
  name text not null,
  type text not null,
  amount bigint not null check (amount > 0),
  due_day integer not null check (due_day between 1 and 31),
  from_day date not null,
  statement_name text not null default '',
  primary key (user_id, id)
);

create table public.one_times (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id text not null,
  name text not null,
  type text not null,
  amount bigint not null check (amount > 0),
  day date not null,
  statement_name text not null default '',
  primary key (user_id, id)
);

create table public.debt_plans (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  account_id text not null,
  payment bigint check (payment >= 0),
  due_day integer check (due_day between 1 and 31),
  primary key (user_id, account_id)
);

create table public.own_debts (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id text not null,
  name text not null,
  type text not null,
  total bigint not null check (total >= 0),
  apr_bps integer,
  payment bigint,
  due_day integer check (due_day between 1 and 31),
  from_day date not null,
  statement_name text not null default '',
  primary key (user_id, id)
);

-- Settled occurrences of expenses, one-time purchases and debts.
create table public.item_payments (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  item_id text not null,
  cycle text not null check (cycle ~ '^\d{4}-\d{2}$'),
  planned bigint not null,
  at timestamptz not null,
  txn_id text,
  skipped boolean not null default false,
  primary key (user_id, item_id, cycle)
);

create table public.goals (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id text not null,
  name text not null,
  target bigint not null check (target > 0),
  by_day date,
  position integer not null default 0,
  primary key (user_id, id)
);

create table public.goal_entries (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id text not null,
  goal_id text not null,
  amount bigint not null,
  at timestamptz not null,
  primary key (user_id, id)
);

create table public.adjustments (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id text not null,
  amount bigint not null,
  at timestamptz not null,
  primary key (user_id, id)
);

create table public.subscription_decisions (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id text not null,
  name text not null,
  status text not null check (status in ('paying', 'cancelled', 'notSubscription')),
  amount bigint not null default 0,
  decided_on date not null,
  primary key (user_id, id)
);

create table public.debt_snapshots (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  day date not null,
  owed bigint not null,
  primary key (user_id, day)
);

-- Access rules ----------------------------------------------------------------

do $$
declare t text;
begin
  -- Plaid data: I can read my rows. Only the Edge Functions write them.
  foreach t in array array['banks', 'accounts', 'transactions', 'liabilities'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format('create policy "read own" on public.%I for select to authenticated using (user_id = (select auth.uid()))', t);
  end loop;
  -- My own entries: full access to my rows, none to anyone else's.
  foreach t in array array['settings', 'txn_overrides', 'deposit_decisions', 'expenses', 'one_times', 'debt_plans', 'own_debts',
    'item_payments', 'goals', 'goal_entries', 'adjustments', 'subscription_decisions', 'debt_snapshots'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format('create policy "own rows" on public.%I for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()))', t);
  end loop;
end $$;

-- Which accounts are in my budget is the one thing the app changes on an account.
grant update (in_budget) on public.accounts to authenticated;
create policy "choose budget accounts" on public.accounts for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- Bank connections, for the Edge Functions only -------------------------------

create function public.plaid_save_item(p_user uuid, p_name text, p_item_id text, p_access_token text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_bank uuid;
begin
  insert into public.banks (user_id, name) values (p_user, p_name) returning id into v_bank;
  insert into private.plaid_items (bank_id, user_id, item_id, access_token) values (v_bank, p_user, p_item_id, p_access_token);
  return v_bank;
end $$;

create function public.plaid_get_item(p_user uuid, p_bank uuid)
returns table (access_token text, cursor text, page_cursor text)
language sql security definer set search_path = '' as $$
  select i.access_token, i.cursor, i.page_cursor from private.plaid_items i where i.bank_id = p_bank and i.user_id = p_user;
$$;

create function public.plaid_save_cursor(p_user uuid, p_bank uuid, p_cursor text, p_page_cursor text)
returns void language sql security definer set search_path = '' as $$
  update private.plaid_items set cursor = p_cursor, page_cursor = p_page_cursor where bank_id = p_bank and user_id = p_user;
$$;

revoke all on function public.plaid_save_item(uuid, text, text, text) from public, anon, authenticated;
revoke all on function public.plaid_get_item(uuid, uuid) from public, anon, authenticated;
revoke all on function public.plaid_save_cursor(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function public.plaid_save_item(uuid, text, text, text) to service_role;
grant execute on function public.plaid_get_item(uuid, uuid) to service_role;
grant execute on function public.plaid_save_cursor(uuid, uuid, text, text) to service_role;
