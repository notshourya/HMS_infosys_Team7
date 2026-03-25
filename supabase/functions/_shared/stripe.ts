import Stripe from "https://esm.sh/stripe@14.25.0?target=deno";

export function getStripeSecretKey(): string {
  const key = Deno.env.get("STRIPE_SECRET_KEY");
  if (!key) throw new Error("Missing STRIPE_SECRET_KEY");
  return key;
}

export function getStripeWebhookSecret(): string {
  const secret = Deno.env.get("STRIPE_WEBHOOK_SECRET");
  if (!secret) throw new Error("Missing STRIPE_WEBHOOK_SECRET");
  return secret;
}

export function getStripeCurrency(): string {
  return (Deno.env.get("STRIPE_CURRENCY") ?? "usd").toLowerCase();
}

export function createStripeClient(): Stripe {
  return new Stripe(getStripeSecretKey(), {
    apiVersion: "2024-06-20",
    httpClient: Stripe.createFetchHttpClient(),
  });
}

export function toSmallestCurrencyUnit(amount: number): number {
  // Assumes 2-decimal currency (e.g., USD). Configure a different strategy if needed.
  if (!Number.isFinite(amount)) throw new Error("Invalid amount");
  return Math.round(amount * 100);
}

