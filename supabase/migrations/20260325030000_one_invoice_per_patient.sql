-- =============================================================================
-- Migration: one invoice per patient
-- One invoice row per patient_id that accumulates all their paid bills.
-- invoice_number is generated once on first insert and never changed.
-- =============================================================================

begin;

-- ---------------------------------------------------------------------------
-- 0. Drop immutability triggers FIRST so subsequent DDL/backfill can run.
--    They are recreated with a service-role exemption at the end of this file.
-- ---------------------------------------------------------------------------
drop trigger if exists invoices_no_update on public.invoices;
drop trigger if exists invoices_no_delete on public.invoices;

-- ---------------------------------------------------------------------------
-- 1. Add patient_id column to invoices (nullable during backfill)
-- ---------------------------------------------------------------------------
alter table public.invoices
  add column if not exists patient_id uuid references auth.users(id);

-- ---------------------------------------------------------------------------
-- 2. Backfill patient_id from bills for all existing invoice rows
-- ---------------------------------------------------------------------------
update public.invoices i
set patient_id = b.patient_id
from public.bills b
where i.bill_id = b.id
  and i.patient_id is null;

-- ---------------------------------------------------------------------------
-- 3. Deduplicate: keep oldest invoice per patient (preserves invoice_number),
--    delete all newer duplicates created by the old per-bill logic.
-- ---------------------------------------------------------------------------
delete from public.invoices
where id in (
  select id
  from (
    select id,
           row_number() over (
             partition by patient_id
             order by created_at asc  -- oldest survives
           ) as rn
    from public.invoices
    where patient_id is not null
  ) ranked
  where rn > 1
);

-- ---------------------------------------------------------------------------
-- 4. Unique index: one invoice row per patient
-- ---------------------------------------------------------------------------
create unique index if not exists invoices_patient_id_unique
  on public.invoices (patient_id);

-- ---------------------------------------------------------------------------
-- 4. Install the new immutability trigger function.
--    Service-role calls are allowed (needed for the upsert in mark_bill_paid).
--    All other callers still get "Invoices are immutable".
-- ---------------------------------------------------------------------------
create or replace function public._deny_invoice_mutations()
returns trigger
language plpgsql
as $$
begin
  -- Service role may update invoices (accumulation upsert).
  if coalesce(
       nullif(current_setting('request.jwt.claim.role', true), ''),
       nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'role', ''),
       ''
     ) = 'service_role' then
    return new;
  end if;
  raise exception 'Invoices are immutable';
end;
$$;

-- Re-create both triggers to pick up the new function body.
drop trigger if exists invoices_no_update on public.invoices;
create trigger invoices_no_update
before update on public.invoices
for each row execute function public._deny_invoice_mutations();

drop trigger if exists invoices_no_delete on public.invoices;
create trigger invoices_no_delete
before delete on public.invoices
for each row execute function public._deny_invoice_mutations();

-- ---------------------------------------------------------------------------
-- 5. Rewrite mark_bill_paid: upsert one invoice per patient
-- ---------------------------------------------------------------------------
create or replace function public.mark_bill_paid(
  p_bill_id uuid,
  p_stripe_payment_intent_id text
)
returns public.invoices
language plpgsql
security definer
set search_path = public
as $$
declare
  v_bill        public.bills;
  v_payment     public.payments;
  v_invoice     public.invoices;
  v_all_amount  numeric(12,2);
  v_all_items   jsonb;
begin
  if not public._is_service_role() then
    raise exception 'mark_bill_paid requires service role';
  end if;

  -- ── Fetch & validate bill ──────────────────────────────────────────────────
  select * into v_bill from public.bills where id = p_bill_id;
  if v_bill.id is null then
    raise exception 'Bill not found';
  end if;

  -- ── Fetch & validate payment ───────────────────────────────────────────────
  select * into v_payment
  from public.payments
  where stripe_payment_intent_id = p_stripe_payment_intent_id
    and bill_id = p_bill_id;

  if v_payment.id is null then
    raise exception 'Payment not found for bill';
  end if;

  if v_payment.status <> 'succeeded' then
    raise exception 'Payment is not succeeded';
  end if;

  if v_bill.status not in ('locked', 'paid') then
    raise exception 'Bill must be locked or already paid to mark paid';
  end if;

  -- ── Idempotency: bill already paid and invoice exists → return it ──────────
  if v_bill.status = 'paid' then
    select * into v_invoice
    from public.invoices
    where patient_id = v_bill.patient_id;
    if v_invoice.id is not null then
      return v_invoice;
    end if;
  end if;

  -- ── Mark this bill as paid ─────────────────────────────────────────────────
  update public.bills
  set status = 'paid'
  where id = p_bill_id;

  -- ── Aggregate total and flattened items across ALL paid bills for patient ──
  select
    coalesce(sum(public.compute_bill_total(b.id)), 0)::numeric(12,2),
    coalesce(
      (
        select jsonb_agg(elem)
        from public.bills b2
        join lateral (
          select jsonb_agg(to_jsonb(bi) order by bi.created_at asc) as arr
          from public.bill_items bi
          where bi.bill_id = b2.id
        ) items_per_bill on true,
        jsonb_array_elements(coalesce(items_per_bill.arr, '[]')) elem
        where b2.patient_id = v_bill.patient_id
          and b2.status = 'paid'
      ),
      '[]'::jsonb
    )
  into v_all_amount, v_all_items
  from public.bills b
  where b.patient_id = v_bill.patient_id
    and b.status = 'paid';

  -- ── Upsert: one invoice row per patient ────────────────────────────────────
  --    ON CONFLICT keeps invoice_number stable; only totals + snapshot change.
  insert into public.invoices (
    bill_id,          -- kept for backwards compat (first bill for this patient)
    patient_id,
    invoice_number,
    final_amount,
    items_snapshot_json,
    paid_at
  ) values (
    p_bill_id,
    v_bill.patient_id,
    public._next_invoice_number(),
    v_all_amount,
    v_all_items,
    now()
  )
  on conflict (patient_id) do update
    set final_amount        = excluded.final_amount,
        items_snapshot_json = excluded.items_snapshot_json,
        paid_at             = excluded.paid_at
        -- invoice_number intentionally excluded (stable after first creation)
  returning * into v_invoice;

  return v_invoice;
end;
$$;

revoke all on function public.mark_bill_paid(uuid,text) from public;
grant execute on function public.mark_bill_paid(uuid,text) to service_role;

-- ---------------------------------------------------------------------------
-- 6. Update RLS: patients can see their invoice via patient_id directly
-- ---------------------------------------------------------------------------
drop policy if exists invoices_select_own on public.invoices;
create policy invoices_select_own
on public.invoices
for select
to authenticated
using (
  patient_id = auth.uid()
  or exists (
    select 1 from public.bills b
    where b.id = invoices.bill_id
      and b.patient_id = auth.uid()
  )
);

commit;
