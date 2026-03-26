-- Billing + Payments (production-grade, Stripe via Edge Functions)
-- Constraints:
-- - Client must never write billing tables directly (RLS + privileges).
-- - All billing mutations happen through SECURITY DEFINER RPC functions.
-- - Bill totals are computed dynamically from bill_items (no stored total on bills).

begin;

-- Dependencies
create extension if not exists pgcrypto;

-- ============================================================================
-- TABLES
-- ============================================================================

create table if not exists public.bills (
  id uuid primary key default gen_random_uuid(),
  consultation_id uuid not null,
  patient_id uuid not null references auth.users(id) on delete restrict,
  status text not null check (status in ('open', 'locked', 'paid', 'cancelled')),
  created_at timestamptz not null default now()
);

-- Only one open bill per consultation.
create unique index if not exists bills_one_open_per_consultation
  on public.bills (consultation_id)
  where status = 'open';

create index if not exists bills_patient_created_at_idx
  on public.bills (patient_id, created_at desc);

create table if not exists public.bill_items (
  id uuid primary key default gen_random_uuid(),
  bill_id uuid not null references public.bills(id) on delete cascade,
  item_type text not null check (item_type in ('consultation', 'medicine', 'lab_test')),
  reference_id uuid,
  description text not null,
  quantity integer not null check (quantity > 0),
  unit_price numeric(12,2) not null check (unit_price >= 0),
  total_price numeric(12,2) not null check (total_price >= 0),
  status text not null check (status in ('active', 'removed')),
  created_at timestamptz not null default now()
);

create index if not exists bill_items_bill_status_idx
  on public.bill_items (bill_id, status);

create index if not exists bill_items_bill_created_at_idx
  on public.bill_items (bill_id, created_at asc);

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  bill_id uuid not null references public.bills(id) on delete restrict,
  stripe_payment_intent_id text not null,
  amount numeric(12,2) not null check (amount >= 0),
  status text not null check (status in ('created', 'processing', 'succeeded', 'failed', 'refunded')),
  created_at timestamptz not null default now()
);

-- Multiple attempts allowed; ensure at most one succeeded payment per bill.
create unique index if not exists payments_one_succeeded_per_bill
  on public.payments (bill_id)
  where status = 'succeeded';

create unique index if not exists payments_unique_payment_intent
  on public.payments (stripe_payment_intent_id);

create index if not exists payments_bill_created_at_idx
  on public.payments (bill_id, created_at desc);

create table if not exists public.invoices (
  id uuid primary key default gen_random_uuid(),
  bill_id uuid not null references public.bills(id) on delete restrict,
  invoice_number text not null unique,
  final_amount numeric(12,2) not null check (final_amount >= 0),
  items_snapshot_json jsonb not null,
  paid_at timestamptz not null,
  created_at timestamptz not null default now()
);

create unique index if not exists invoices_one_per_bill
  on public.invoices (bill_id);

-- ============================================================================
-- IMMUTABILITY (invoices)
-- ============================================================================

create or replace function public._deny_invoice_mutations()
returns trigger
language plpgsql
as $$
begin
  raise exception 'Invoices are immutable';
end;
$$;

drop trigger if exists invoices_no_update on public.invoices;
create trigger invoices_no_update
before update on public.invoices
for each row execute function public._deny_invoice_mutations();

drop trigger if exists invoices_no_delete on public.invoices;
create trigger invoices_no_delete
before delete on public.invoices
for each row execute function public._deny_invoice_mutations();

-- ============================================================================
-- ROW LEVEL SECURITY (RLS)
-- ============================================================================

alter table public.bills enable row level security;
alter table public.bill_items enable row level security;
alter table public.payments enable row level security;
alter table public.invoices enable row level security;

-- Patients: can view own bills/items/payments; cannot write directly.
drop policy if exists bills_select_own on public.bills;
create policy bills_select_own
on public.bills
for select
to authenticated
using (patient_id = auth.uid());

drop policy if exists bill_items_select_own on public.bill_items;
create policy bill_items_select_own
on public.bill_items
for select
to authenticated
using (
  exists (
    select 1 from public.bills b
    where b.id = bill_items.bill_id
      and b.patient_id = auth.uid()
  )
);

drop policy if exists payments_select_own on public.payments;
create policy payments_select_own
on public.payments
for select
to authenticated
using (
  exists (
    select 1 from public.bills b
    where b.id = payments.bill_id
      and b.patient_id = auth.uid()
  )
);

-- Admins: can view invoices (assumes a `profiles` table with `role` column).
-- If your schema uses a different role table, adjust this policy accordingly.
drop policy if exists invoices_select_admin on public.invoices;
create policy invoices_select_admin
on public.invoices
for select
to authenticated
using (
  exists (
    select 1
    from public.profiles p
    where p.id = auth.uid()
      and p.role = 'admin'
  )
);

-- Patients: can view invoices for their own bills (optional; safe).
drop policy if exists invoices_select_own on public.invoices;
create policy invoices_select_own
on public.invoices
for select
to authenticated
using (
  exists (
    select 1
    from public.bills b
    where b.id = invoices.bill_id
      and b.patient_id = auth.uid()
  )
);

-- No direct inserts/updates/deletes from client roles.
revoke insert, update, delete on public.bills from anon, authenticated;
revoke insert, update, delete on public.bill_items from anon, authenticated;
revoke insert, update, delete on public.payments from anon, authenticated;
revoke insert, update, delete on public.invoices from anon, authenticated;

commit;

