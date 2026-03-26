# Supabase Billing + Stripe

This folder contains the **production-grade billing system** for HMS Team 7:

- **Postgres tables + RLS**: `supabase/migrations/*_billing*.sql`
- **RPC functions (single source of truth for mutations)**: `compute_bill_total`, `lock_bill`, `mark_bill_paid`, etc.
- **Edge Functions (all Stripe communication)**:
  - `create-stripe-payment-intent`
  - `stripe-webhook` (finalizes bills as paid)

## Environment variables (Edge Functions)

Set these in Supabase → Project Settings → Functions (or via CLI secrets):

- `SUPABASE_URL`
- `SUPABASE_ANON_KEY`
- `SERVICE_ROLE_KEY` (Supabase service role key)
- `STRIPE_SECRET_KEY` (Stripe **secret**, never on iOS)
- `STRIPE_WEBHOOK_SECRET`
- `STRIPE_CURRENCY` (default `usd`)

## Stripe Webhook

Configure Stripe to send these events to the deployed webhook function:

- `payment_intent.succeeded`
- `payment_intent.payment_failed`
- `charge.refunded`

Endpoint (Supabase):

- `/functions/v1/stripe-webhook`

## iOS config

Add **only** the Stripe *publishable* key to app config:

- `STRIPE_PUBLISHABLE_KEY` in `LocalSecrets.xcconfig` (or CI build settings)

All server-side Stripe secrets stay in Edge Function environment variables.

