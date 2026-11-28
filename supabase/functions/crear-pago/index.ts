// =====================================================================
// Edge Function: crear-pago (PayPal)
//
// Crea una orden de PayPal por el saldo de un pedido y devuelve la URL
// donde el cliente aprueba el pago (con su cuenta PayPal o con tarjeta).
//
// Seguridad:
//  - El monto NO viene de la app: la base de datos lo calcula con
//    datos_pago_en_linea(), que además comprueba (con el JWT del propio
//    cliente) que el pedido es suyo y tiene cotización aceptada.
//  - Las credenciales de PayPal (PAYPAL_CLIENT_ID / PAYPAL_CLIENT_SECRET)
//    viven solo aquí, como secretos de Supabase.
//
// Cuerpo: {"pedido_id": "<uuid>"}   →   {"url": "https://www.paypal.com/checkoutnow?token=..."}
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function respuesta(cuerpo: unknown, status = 200): Response {
  return new Response(JSON.stringify(cuerpo), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });
}

const RE_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function basePayPal(): string {
  return (Deno.env.get("PAYPAL_ENTORNO") ?? "sandbox").toLowerCase() === "live"
    ? "https://api-m.paypal.com"
    : "https://api-m.sandbox.paypal.com";
}

async function tokenPayPal(): Promise<string> {
  const id = Deno.env.get("PAYPAL_CLIENT_ID") ?? "";
  const secreto = Deno.env.get("PAYPAL_CLIENT_SECRET") ?? "";
  const r = await fetch(`${basePayPal()}/v1/oauth2/token`, {
    method: "POST",
    headers: {
      Authorization: `Basic ${btoa(`${id}:${secreto}`)}`,
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: "grant_type=client_credentials",
  });
  if (!r.ok) throw new Error(`PayPal OAuth respondió ${r.status}: ${(await r.text()).slice(0, 300)}`);
  return (await r.json()).access_token;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return respuesta({ error: "Método no permitido" }, 405);

  if (!Deno.env.get("PAYPAL_CLIENT_ID") || !Deno.env.get("PAYPAL_CLIENT_SECRET")) {
    return respuesta({ error: "El pago con PayPal no está configurado." }, 503);
  }

  let cuerpo: { pedido_id?: string };
  try {
    cuerpo = await req.json();
  } catch {
    return respuesta({ error: "JSON inválido" }, 400);
  }
  const pedidoId = String(cuerpo.pedido_id ?? "");
  if (!RE_UUID.test(pedidoId)) return respuesta({ error: "Pedido no válido." }, 400);

  const url = Deno.env.get("SUPABASE_URL")!;
  const comoCliente = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // La base decide si se puede pagar y cuánto (saldo real).
  const { data: datos, error } = await comoCliente.rpc("datos_pago_en_linea", { p_pedido: pedidoId });
  if (error) return respuesta({ error: error.message }, 400);
  const saldo = (Math.round(Number(datos.saldo) * 100) / 100).toFixed(2);
  const regreso = `${url}/functions/v1/webhook-pago?regreso=1&pedido=${pedidoId}`;

  try {
    const acceso = await tokenPayPal();
    const r = await fetch(`${basePayPal()}/v2/checkout/orders`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${acceso}`,
        "Content-Type": "application/json",
        // Idempotencia: el mismo saldo en el mismo minuto no crea dos órdenes.
        "PayPal-Request-Id": `${pedidoId}-${saldo}-${Math.floor(Date.now() / 60000)}`,
      },
      body: JSON.stringify({
        intent: "CAPTURE",
        purchase_units: [{
          reference_id: pedidoId,
          custom_id: pedidoId,
          description: `LavaYa · Pedido #${datos.numero_pedido}`,
          amount: { currency_code: "MXN", value: saldo },
        }],
        payment_source: {
          paypal: {
            experience_context: {
              brand_name: "LavaYa",
              locale: "es-MX",
              shipping_preference: "NO_SHIPPING",
              user_action: "PAY_NOW",
              return_url: `${regreso}&resultado=aprobado`,
              cancel_url: `${regreso}&resultado=cancelado`,
            },
          },
        },
      }),
    });
    const texto = await r.text();
    if (!r.ok) {
      console.error("PayPal respondió", r.status, texto.slice(0, 500));
      return respuesta({ error: "PayPal no pudo crear el cobro. Inténtalo más tarde." }, 502);
    }
    const orden = JSON.parse(texto);
    const enlace = (orden.links ?? []).find((l: { rel: string }) => l.rel === "payer-action" || l.rel === "approve");
    if (!enlace) return respuesta({ error: "PayPal no devolvió el enlace de pago." }, 502);
    return respuesta({ url: enlace.href, orden_id: orden.id, monto: Number(saldo) });
  } catch (e) {
    console.error(e);
    return respuesta({ error: "No se pudo conectar con PayPal. Inténtalo más tarde." }, 502);
  }
});
