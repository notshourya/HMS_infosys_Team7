import { createServiceClient, createUserClient } from "../_shared/supabase.ts";
import { createStripeClient, getStripeCurrency, toSmallestCurrencyUnit } from "../_shared/stripe.ts";

type CreatePaymentIntentRequest = {
  bill_id: string;
};

function json(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json(405, { error: "Method not allowed" });

  const userToken = req.headers.get("X-Supabase-User-Token");
  if (!userToken) return json(401, { error: "Missing user token" });

  // #region agent log
  fetch("http://127.0.0.1:7243/ingest/561d9114-2a9a-4744-9a75-c2fa89d598cb", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      location: "create-stripe-payment-intent/index.ts:auth",
      message: "Incoming request auth header",
      data: { hasUserToken: !!userToken },
      runId: "pre-fix",
      hypothesisId: "H1",
      timestamp: Date.now(),
    }),
  }).catch(() => {});
  // #endregion

  let payload: CreatePaymentIntentRequest;
  try {
    payload = await req.json();
  } catch {
    return json(400, { error: "Invalid JSON body" });
  }

  if (!payload?.bill_id) return json(400, { error: "bill_id is required" });

  const userClient = createUserClient(`Bearer ${userToken}`);
  const serviceClient = createServiceClient();

  // 1) Verify auth user owns the bill (RLS enforces this on the user client).
  const { data: bill, error: billErr } = await userClient
    .from("bills")
    .select("id, consultation_id, patient_id, status")
    .eq("id", payload.bill_id)
    .maybeSingle();

  // #region agent log
  fetch("http://127.0.0.1:7243/ingest/561d9114-2a9a-4744-9a75-c2fa89d598cb", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      location: "create-stripe-payment-intent/index.ts:billLookup",
      message: "Bill lookup result",
      data: {
        hasBillError: !!billErr,
        billErrorMessage: billErr?.message ?? null,
        billFound: !!bill,
      },
      runId: "pre-fix",
      hypothesisId: "H1",
      timestamp: Date.now(),
    }),
  }).catch(() => {});
  // #endregion

  if (billErr) return json(400, { error: "Failed to load bill", details: billErr.message });
  if (!bill) return json(403, { error: "Not authorized for bill" });

  // 2) Lock bill (idempotent).
  const { data: lockedBill, error: lockErr } = await serviceClient.rpc("lock_bill", {
    p_bill_id: bill.id,
  });
  if (lockErr) return json(400, { error: "Failed to lock bill", details: lockErr.message });
  if (!lockedBill) return json(500, { error: "Locking bill returned no data" });

  // 3) Compute bill total.
  const { data: total, error: totalErr } = await serviceClient.rpc("compute_bill_total", {
    p_bill_id: bill.id,
  });
  if (totalErr) return json(400, { error: "Failed to compute total", details: totalErr.message });

  const totalNumber = Number(total ?? 0);
  if (!Number.isFinite(totalNumber) || totalNumber <= 0) {
    return json(400, { error: "Bill total must be > 0" });
  }

  // 4) Convert total to smallest currency unit.
  const amount = toSmallestCurrencyUnit(totalNumber);

  // 5) Create Stripe PaymentIntent.
  const stripe = createStripeClient();
  const currency = getStripeCurrency();

  // Best-effort attempt counter for deterministic idempotency key.
  const { count: attemptCount } = await serviceClient
    .from("payments")
    .select("id", { count: "exact", head: true })
    .eq("bill_id", bill.id);
  const attemptNo = (attemptCount ?? 0) + 1;

  const paymentIntent = await stripe.paymentIntents.create(
    {
      amount,
      currency,
      automatic_payment_methods: { enabled: true },
      metadata: {
        bill_id: bill.id,
        consultation_id: bill.consultation_id,
        patient_id: bill.patient_id,
      },
    },
    {
      idempotencyKey: `${bill.id}:${amount}:${attemptNo}`,
    },
  );

  if (!paymentIntent.client_secret) {
    return json(500, { error: "Stripe did not return client_secret" });
  }

  // 6) Insert payment row in payments table (via RPC).
  const { data: paymentRow, error: payErr } = await serviceClient.rpc("create_payment_attempt", {
    p_bill_id: bill.id,
    p_stripe_payment_intent_id: paymentIntent.id,
    p_amount: totalNumber,
  });
  if (payErr) return json(400, { error: "Failed to record payment attempt", details: payErr.message });

  // 7) Return client_secret to iOS.
  return json(200, {
    bill_id: bill.id,
    payment_id: paymentRow?.id,
    stripe_payment_intent_id: paymentIntent.id,
    client_secret: paymentIntent.client_secret,
    amount,
    currency,
  });
});

