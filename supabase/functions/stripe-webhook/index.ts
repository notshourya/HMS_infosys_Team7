import { createServiceClient } from "../_shared/supabase.ts";
import { createStripeClient, getStripeWebhookSecret } from "../_shared/stripe.ts";
import Stripe from "https://esm.sh/stripe@14.25.0?target=deno";

function json(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json(405, { error: "Method not allowed" });

  const signature = req.headers.get("stripe-signature");
  if (!signature) return json(400, { error: "Missing stripe-signature header" });

  const rawBody = await req.arrayBuffer();
  const stripe = createStripeClient();
  const webhookSecret = getStripeWebhookSecret().trim();
  const cryptoProvider = Stripe.createSubtleCryptoProvider();

  let event;
  try {
    event = await stripe.webhooks.constructEventAsync(
      new Uint8Array(rawBody),
      signature,
      webhookSecret,
      undefined,
      cryptoProvider
    );
  } catch (err: any) {
    return json(400, { error: "Invalid webhook signature", details: err?.message ?? String(err) });
  }

  const serviceClient = createServiceClient();

  try {
    switch (event.type) {
      case "payment_intent.succeeded": {
        const pi = event.data.object as { id: string; metadata?: Record<string, string> };
        const billId = pi.metadata?.bill_id;
        if (!billId) throw new Error("Missing bill_id in PaymentIntent metadata");

        await serviceClient.rpc("set_payment_status_by_intent", {
          p_stripe_payment_intent_id: pi.id,
          p_status: "succeeded",
        });

        // Finalize bill via RPC (idempotent).
        await serviceClient.rpc("mark_bill_paid", {
          p_bill_id: billId,
          p_stripe_payment_intent_id: pi.id,
        });

        return json(200, { received: true });
      }

      case "payment_intent.payment_failed": {
        const pi = event.data.object as { id: string };
        await serviceClient.rpc("set_payment_status_by_intent", {
          p_stripe_payment_intent_id: pi.id,
          p_status: "failed",
        });
        return json(200, { received: true });
      }

      case "charge.refunded": {
        const charge = event.data.object as { payment_intent: string | null };
        const piId = charge.payment_intent;
        if (!piId) return json(200, { received: true, ignored: "No payment_intent on charge" });

        await serviceClient.rpc("set_payment_status_by_intent", {
          p_stripe_payment_intent_id: piId,
          p_status: "refunded",
        });
        return json(200, { received: true });
      }

      default:
        return json(200, { received: true, ignored: event.type });
    }
  } catch (err: any) {
    return json(500, { error: "Webhook handler error", details: err?.message ?? String(err) });
  }
});

