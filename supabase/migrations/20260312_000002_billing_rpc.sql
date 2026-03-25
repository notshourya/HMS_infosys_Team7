begin;

-- ============================================================================
-- Helpers
-- ============================================================================

create or replace function public._is_service_role()
returns boolean
language sql
stable
as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'role', ''),
    ''
  ) = 'service_role';
$$;

-- ============================================================================
-- compute_bill_total(bill_id)
-- ============================================================================

create or replace function public.compute_bill_total(p_bill_id uuid)
returns numeric(12,2)
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(sum(bi.total_price), 0)::numeric(12,2)
  from public.bill_items bi
  where bi.bill_id = p_bill_id
    and bi.status = 'active';
$$;

revoke all on function public.compute_bill_total(uuid) from public;
grant execute on function public.compute_bill_total(uuid) to authenticated;

-- ============================================================================
-- create_consultation_bill(consultation_id, patient_id, fee)
-- Creates bill + consultation line item.
-- Only intended for server/admin workflows (service_role).
-- ============================================================================

create or replace function public.create_consultation_bill(
  p_consultation_id uuid,
  p_patient_id uuid,
  p_consultation_fee numeric(12,2),
  p_description text default 'Consultation fee'
)
returns public.bills
language plpgsql
security definer
set search_path = public
as $$
declare
  v_bill public.bills;
begin
  if not public._is_service_role() then
    raise exception 'create_consultation_bill requires service role';
  end if;

  if p_consultation_fee < 0 then
    raise exception 'Invalid consultation fee';
  end if;

  -- Reuse existing open bill if present (enforced by partial unique index).
  select b.* into v_bill
  from public.bills b
  where b.consultation_id = p_consultation_id
    and b.status = 'open'
  limit 1;

  if v_bill.id is null then
    insert into public.bills (consultation_id, patient_id, status)
    values (p_consultation_id, p_patient_id, 'open')
    returning * into v_bill;
  end if;

  -- Ensure consultation item exists exactly once (active).
  if not exists (
    select 1 from public.bill_items bi
    where bi.bill_id = v_bill.id
      and bi.item_type = 'consultation'
      and bi.status = 'active'
  ) then
    insert into public.bill_items (
      bill_id, item_type, reference_id, description, quantity, unit_price, total_price, status
    ) values (
      v_bill.id,
      'consultation',
      p_consultation_id,
      p_description,
      1,
      p_consultation_fee,
      (1 * p_consultation_fee)::numeric(12,2),
      'active'
    );
  end if;

  return v_bill;
end;
$$;

revoke all on function public.create_consultation_bill(uuid,uuid,numeric,text) from public;
grant execute on function public.create_consultation_bill(uuid,uuid,numeric,text) to service_role;

-- ============================================================================
-- add_bill_item(...)
-- Rules:
-- - bill must be open
-- - quantity must be > 0
-- ============================================================================

create or replace function public.add_bill_item(
  p_bill_id uuid,
  p_item_type text,
  p_reference_id uuid,
  p_description text,
  p_quantity integer,
  p_unit_price numeric(12,2)
)
returns public.bill_items
language plpgsql
security definer
set search_path = public
as $$
declare
  v_bill public.bills;
  v_item public.bill_items;
begin
  select * into v_bill from public.bills where id = p_bill_id;
  if v_bill.id is null then
    raise exception 'Bill not found';
  end if;

  if not public._is_service_role() then
    -- Only owner can add items, but typical flows will run server-side.
    if auth.uid() is null or v_bill.patient_id <> auth.uid() then
      raise exception 'Not authorized';
    end if;
  end if;

  if v_bill.status <> 'open' then
    raise exception 'Bill must be open to add items';
  end if;

  if p_quantity is null or p_quantity <= 0 then
    raise exception 'Invalid quantity';
  end if;

  if p_unit_price is null or p_unit_price < 0 then
    raise exception 'Invalid unit price';
  end if;

  if p_item_type not in ('medicine', 'lab_test') then
    raise exception 'Invalid item_type';
  end if;

  if p_description is null or length(btrim(p_description)) = 0 then
    raise exception 'Description required';
  end if;

  insert into public.bill_items (
    bill_id, item_type, reference_id, description, quantity, unit_price, total_price, status
  ) values (
    p_bill_id,
    p_item_type,
    p_reference_id,
    p_description,
    p_quantity,
    p_unit_price,
    (p_quantity * p_unit_price)::numeric(12,2),
    'active'
  )
  returning * into v_item;

  return v_item;
end;
$$;

revoke all on function public.add_bill_item(uuid,text,uuid,text,integer,numeric) from public;
grant execute on function public.add_bill_item(uuid,text,uuid,text,integer,numeric) to authenticated, service_role;

-- ============================================================================
-- remove_bill_item(bill_item_id)
-- Marks item status = removed.
-- ============================================================================

create or replace function public.remove_bill_item(p_bill_item_id uuid)
returns public.bill_items
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item public.bill_items;
  v_bill public.bills;
begin
  select * into v_item from public.bill_items where id = p_bill_item_id;
  if v_item.id is null then
    raise exception 'Bill item not found';
  end if;

  select * into v_bill from public.bills where id = v_item.bill_id;
  if v_bill.id is null then
    raise exception 'Bill not found';
  end if;

  if not public._is_service_role() then
    if auth.uid() is null or v_bill.patient_id <> auth.uid() then
      raise exception 'Not authorized';
    end if;
  end if;

  if v_bill.status <> 'open' then
    raise exception 'Bill must be open to remove items';
  end if;

  update public.bill_items
  set status = 'removed'
  where id = p_bill_item_id
  returning * into v_item;

  return v_item;
end;
$$;

revoke all on function public.remove_bill_item(uuid) from public;
grant execute on function public.remove_bill_item(uuid) to authenticated, service_role;

-- ============================================================================
-- lock_bill(bill_id)
-- Sets bill status = locked.
-- Idempotent: open->locked; locked stays locked.
-- ============================================================================

create or replace function public.lock_bill(p_bill_id uuid)
returns public.bills
language plpgsql
security definer
set search_path = public
as $$
declare
  v_bill public.bills;
begin
  select * into v_bill from public.bills where id = p_bill_id;
  if v_bill.id is null then
    raise exception 'Bill not found';
  end if;

  if not public._is_service_role() then
    if auth.uid() is null or v_bill.patient_id <> auth.uid() then
      raise exception 'Not authorized';
    end if;
  end if;

  if v_bill.status = 'paid' then
    raise exception 'Bill already paid';
  end if;
  if v_bill.status = 'cancelled' then
    raise exception 'Bill cancelled';
  end if;

  if v_bill.status = 'open' then
    update public.bills set status = 'locked'
    where id = p_bill_id
    returning * into v_bill;
  end if;

  return v_bill;
end;
$$;

revoke all on function public.lock_bill(uuid) from public;
grant execute on function public.lock_bill(uuid) to authenticated, service_role;

-- ============================================================================
-- Payment attempt helpers (writes via RPC, called by Edge Functions)
-- ============================================================================

create or replace function public.create_payment_attempt(
  p_bill_id uuid,
  p_stripe_payment_intent_id text,
  p_amount numeric(12,2)
)
returns public.payments
language plpgsql
security definer
set search_path = public
as $$
declare
  v_bill public.bills;
  v_payment public.payments;
begin
  if not public._is_service_role() then
    raise exception 'create_payment_attempt requires service role';
  end if;

  select * into v_bill from public.bills where id = p_bill_id;
  if v_bill.id is null then
    raise exception 'Bill not found';
  end if;

  if v_bill.status <> 'locked' then
    raise exception 'Bill must be locked before payment';
  end if;

  insert into public.payments (bill_id, stripe_payment_intent_id, amount, status)
  values (p_bill_id, p_stripe_payment_intent_id, p_amount, 'created')
  returning * into v_payment;

  return v_payment;
end;
$$;

revoke all on function public.create_payment_attempt(uuid,text,numeric) from public;
grant execute on function public.create_payment_attempt(uuid,text,numeric) to service_role;

create or replace function public.set_payment_status_by_intent(
  p_stripe_payment_intent_id text,
  p_status text
)
returns public.payments
language plpgsql
security definer
set search_path = public
as $$
declare
  v_payment public.payments;
begin
  if not public._is_service_role() then
    raise exception 'set_payment_status_by_intent requires service role';
  end if;

  if p_status not in ('created','processing','succeeded','failed','refunded') then
    raise exception 'Invalid payment status';
  end if;

  select * into v_payment
  from public.payments
  where stripe_payment_intent_id = p_stripe_payment_intent_id;

  if v_payment.id is null then
    raise exception 'Payment not found';
  end if;

  -- Idempotent updates: allow same status, or forward progress. Prevent succeeded -> failed regressions.
  if v_payment.status = 'succeeded' and p_status <> 'succeeded' then
    return v_payment;
  end if;

  update public.payments
  set status = p_status
  where id = v_payment.id
  returning * into v_payment;

  return v_payment;
end;
$$;

revoke all on function public.set_payment_status_by_intent(text,text) from public;
grant execute on function public.set_payment_status_by_intent(text,text) to service_role;

-- ============================================================================
-- mark_bill_paid(bill_id, payment_intent_id)
-- Only called by Stripe webhook (service_role).
-- Actions:
-- - set bill status to paid
-- - generate immutable invoice snapshot
-- ============================================================================

create sequence if not exists public.invoice_number_seq;

create or replace function public._next_invoice_number()
returns text
language sql
volatile
as $$
  select 'INV-' || to_char(now(), 'YYYYMMDD') || '-' || lpad(nextval('public.invoice_number_seq')::text, 6, '0');
$$;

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
  v_bill public.bills;
  v_payment public.payments;
  v_invoice public.invoices;
  v_amount numeric(12,2);
  v_items jsonb;
begin
  if not public._is_service_role() then
    raise exception 'mark_bill_paid requires service role';
  end if;

  select * into v_bill from public.bills where id = p_bill_id;
  if v_bill.id is null then
    raise exception 'Bill not found';
  end if;

  -- Idempotency: if invoice already exists, return it.
  select * into v_invoice from public.invoices where bill_id = p_bill_id;
  if v_invoice.id is not null then
    return v_invoice;
  end if;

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

  if v_bill.status = 'paid' then
    -- In case bill got paid but invoice missing (should not happen), still create invoice snapshot.
    null;
  elsif v_bill.status <> 'locked' then
    raise exception 'Bill must be locked to mark paid';
  end if;

  v_amount := public.compute_bill_total(p_bill_id);

  select coalesce(jsonb_agg(to_jsonb(bi) order by bi.created_at asc), '[]'::jsonb)
  into v_items
  from public.bill_items bi
  where bi.bill_id = p_bill_id;

  update public.bills
  set status = 'paid'
  where id = p_bill_id;

  insert into public.invoices (
    bill_id,
    invoice_number,
    final_amount,
    items_snapshot_json,
    paid_at
  ) values (
    p_bill_id,
    public._next_invoice_number(),
    v_amount,
    v_items,
    now()
  )
  returning * into v_invoice;

  return v_invoice;
end;
$$;

revoke all on function public.mark_bill_paid(uuid,text) from public;
grant execute on function public.mark_bill_paid(uuid,text) to service_role;

commit;

