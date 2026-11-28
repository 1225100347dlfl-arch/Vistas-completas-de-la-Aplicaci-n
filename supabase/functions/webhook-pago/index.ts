// =====================================================================
// Edge Function: webhook-pago (PayPal)
//
// 1) GET ?regreso=1&pedido=...&token=<orden> : PayPal regresa aquí cuando el
//    cliente aprueba el pago. Se CAPTURA el cobro en PayPal, se revisa lo que
//    responde PayPal (estado, monto, moneda y pedido) y solo entonces se
//    registra con registrar_pago_proveedor() (función que únicamente puede
//    ejecutar el servidor). Después redirige a la app:
//    io.lavaya.app://pago/pedidos/<id>
// 2) POST de webhooks de PayPal (PAYMENT.CAPTURE.*): no se confía en el
//    contenido; se consulta el cobro directamente a la API de PayPal y se
//    actualiza su estado (pendiente → completado, reembolsos, rechazos).
//
// verify_jwt = false (PayPal no envía JWT de Supabase).
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";

const RE_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const RE_ID_PAYPAL = /^[A-Z0-9]{5,40}$/;

function json(cuerpo: unknown, status = 200): Response {
  return new Response(JSON.stringify(cuerpo), { status, headers: { "Content-Type": "application/json" } });
}

function volverALaApp(pedido: string): Response {
  const destino = RE_UUID.test(pedido) ? `io.lavaya.app://pago/pedidos/${pedido}` : "io.lavaya.app://pago/inicio";
  return new Response(null, { status: 302, headers: { Location: destino } });
}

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
  if (!r.ok) throw new Error(`PayPal OAuth respondió ${r.status}`);
  return (await r.json()).access_token;
}

function estadoInterno(status: string): "pendiente" | "confirmado" | "fallido" | "reembolsado" {
  switch (status) {
    case "COMPLETED":
      return "confirmado";
    case "DECLINED":
    case "FAILED":
      return "fallido";
    case "REFUNDED":
    case "PARTIALLY_REFUNDED":
      return "reembolsado";
    default: // PENDING
      return "pendiente";
  }
}

interface Cobro {
  id: string;
  status: string;
  custom_id?: string;
  amount: { currency_code: string; value: string };
}

// Registra un cobro de PayPal ya verificado con la API de PayPal.
async function registrar(cobro: Cobro, pedidoEsperado?: string): Promise<string | null> {
  const pedido = cobro.custom_id ?? pedidoEsperado ?? "";
  if (!RE_UUID.test(pedido)) return "El cobro no pertenece a un pedido de LavaYa.";
  if (pedidoEsperado && pedido !== pedidoEsperado) return "El cobro no corresponde a este pedido.";
  if (cobro.amount?.currency_code !== "MXN") return "Moneda no válida.";
  const monto = Number(cobro.amount?.value);
  if (!(monto > 0)) return "Monto no válido.";

  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { error } = await db.rpc("registrar_pago_proveedor", {
    p_pedido: pedido,
    p_monto: monto,
    p_proveedor: "paypal",
    p_referencia_externa: cobro.id,
    p_estado: estadoInterno(cobro.status),
    p_datos: { status: cobro.status, capture_id: cobro.id },
  });
  return error ? error.message : null;
}

Deno.serve(async (req) => {
  const u = new URL(req.url);

  // --- Regreso del navegador después de aprobar (o cancelar) en PayPal ---
  if (req.method === "GET" && u.searchParams.get("regreso") === "1") {
    const pedido = u.searchParams.get("pedido") ?? "";
    const orden = u.searchParams.get("token") ?? "";
    if (u.searchParams.get("resultado") !== "aprobado" || !RE_ID_PAYPAL.test(orden) || !RE_UUID.test(pedido)) {
      return volverALaApp(pedido);
    }
    try {
      const acceso = await tokenPayPal();
      let r = await fetch(`${basePayPal()}/v2/checkout/orders/${orden}/capture`, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${acceso}`,
          "Content-Type": "application/json",
          "PayPal-Request-Id": `captura-${orden}`,
        },
      });
      if (r.status === 422) {
        // Ya se había capturado (p. ej. el navegador recargó): se consulta la orden.
        r = await fetch(`${basePayPal()}/v2/checkout/orders/${orden}`, {
          headers: { Authorization: `Bearer ${acceso}` },
        });
      }
      if (!r.ok) {
        console.error("No se pudo capturar la orden", orden, r.status, (await r.text()).slice(0, 300));
        return volverALaApp(pedido);
      }
      const datos = await r.json();
      const cobro: Cobro | undefined = datos.purchase_units?.[0]?.payments?.captures?.[0];
      if (cobro) {
        cobro.custom_id = cobro.custom_id ?? datos.purchase_units?.[0]?.custom_id;
        const problema = await registrar(cobro, pedido);
        if (problema) console.error("Cobro no registrado", orden, problema);
      }
    } catch (e) {
      console.error(e);
    }
    return volverALaApp(pedido);
  }

  // --- Webhooks de PayPal ---
  if (req.method !== "POST") return json({ error: "Método no permitido" }, 405);
  if (!Deno.env.get("PAYPAL_CLIENT_ID")) return json({ error: "PayPal no configurado" }, 503);

  let evento: { event_type?: string; resource?: { id?: string; links?: { rel: string; href: string }[] } };
  try {
    evento = await req.json();
  } catch {
    return json({ error: "JSON inválido" }, 400);
  }
  const tipo = String(evento.event_type ?? "");
  if (!tipo.startsWith("PAYMENT.CAPTURE.")) return json({ ok: true, ignorado: true });

  // En un reembolso el recurso es el reembolso; el cobro es el enlace "up".
  let cobroId = String(evento.resource?.id ?? "");
  if (tipo === "PAYMENT.CAPTURE.REFUNDED") {
    const arriba = evento.resource?.links?.find((l) => l.rel === "up")?.href ?? "";
    cobroId = arriba.split("/").pop() ?? "";
  }
  if (!RE_ID_PAYPAL.test(cobroId)) return json({ ok: true, ignorado: "sin cobro" });

  try {
    const acceso = await tokenPayPal();
    // Fuente de verdad: la API de PayPal, no el contenido del aviso.
    const r = await fetch(`${basePayPal()}/v2/payments/captures/${cobroId}`, {
      headers: { Authorization: `Bearer ${acceso}` },
    });
    if (!r.ok) return json({ error: "No se pudo consultar el cobro" }, 502); // PayPal reintentará
    const problema = await registrar(await r.json());
    if (problema) {
      console.error("Cobro no registrado", cobroId, problema);
      return json({ ok: true, ignorado: problema });
    }
    return json({ ok: true });
  } catch (e) {
    console.error(e);
    return json({ error: "Error interno" }, 500);
  }
});
