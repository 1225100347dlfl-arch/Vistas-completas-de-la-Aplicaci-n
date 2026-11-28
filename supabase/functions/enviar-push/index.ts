// =====================================================================
// Edge Function: enviar-push
//
// La llama la base de datos (trigger notificaciones_push vía pg_net) cada vez
// que se inserta una notificación. Envía el push con Firebase Cloud Messaging
// (API HTTP v1) a todos los dispositivos activos del usuario.
//
// Seguridad:
//  - No usa JWT de usuario (verify_jwt = false); exige el encabezado
//    x-push-secret igual al secreto PUSH_WEBHOOK_SECRET.
//  - Las credenciales de Firebase (cuenta de servicio) viven solo aquí, como
//    secreto FIREBASE_SERVICE_ACCOUNT. Nunca en la app.
//
// Evita duplicados: "reclama" la notificación (pendiente → enviando) con un
// UPDATE condicional; si dos llamadas llegan a la vez, solo una la envía.
// Además usa la notificación como "tag" de Android, así el sistema reemplaza
// en lugar de duplicar.
//
// Cuerpo aceptado:
//   {"notificacion_id": "<uuid>"}           envía una
//   {"procesar_pendientes": true}           reintenta las pendientes/error
// =====================================================================
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";

const MAX_INTENTOS = 5;

interface Notificacion {
  id: string;
  usuario_id: string;
  pedido_id: string | null;
  cotizacion_id: string | null;
  titulo: string;
  mensaje: string;
  tipo: string;
  push_intentos: number;
}

interface CuentaServicio {
  project_id: string;
  client_email: string;
  private_key: string;
}

// ---------------------------------------------------------------------
// Utilidades
// ---------------------------------------------------------------------
function respuesta(cuerpo: unknown, status = 200): Response {
  return new Response(JSON.stringify(cuerpo), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function igualesSeguro(a: string, b: string): boolean {
  const ea = new TextEncoder().encode(a);
  const eb = new TextEncoder().encode(b);
  if (ea.length !== eb.length) return false;
  let diff = 0;
  for (let i = 0; i < ea.length; i++) diff |= ea[i] ^ eb[i];
  return diff === 0;
}

function base64url(datos: Uint8Array | string): string {
  const bytes = typeof datos === "string" ? new TextEncoder().encode(datos) : datos;
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function leerCuentaServicio(): CuentaServicio {
  const crudo = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
  if (!crudo) throw new Error("Falta el secreto FIREBASE_SERVICE_ACCOUNT");
  // Se acepta el JSON tal cual o codificado en base64.
  const texto = crudo.trim().startsWith("{") ? crudo : new TextDecoder().decode(
    Uint8Array.from(atob(crudo.trim()), (c) => c.charCodeAt(0)),
  );
  const json = JSON.parse(texto);
  if (!json.project_id || !json.client_email || !json.private_key) {
    throw new Error("FIREBASE_SERVICE_ACCOUNT no tiene project_id, client_email y private_key");
  }
  return json as CuentaServicio;
}

// ---------------------------------------------------------------------
// Token OAuth2 de Google firmado con la cuenta de servicio (RS256).
// Se guarda en memoria mientras la función siga "caliente".
// ---------------------------------------------------------------------
let tokenCache: { valor: string; expira: number } | null = null;

async function tokenGoogle(cuenta: CuentaServicio): Promise<string> {
  const ahora = Math.floor(Date.now() / 1000);
  if (tokenCache && tokenCache.expira - 60 > ahora) return tokenCache.valor;

  const encabezado = base64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const reclamos = base64url(JSON.stringify({
    iss: cuenta.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: ahora,
    exp: ahora + 3600,
  }));
  const sinFirma = `${encabezado}.${reclamos}`;

  const pem = cuenta.private_key
    .replace(/\\n/g, "\n")
    .replace("-----BEGIN PRIVATE KEY-----", "")
    .replace("-----END PRIVATE KEY-----", "")
    .replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const llave = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const firma = new Uint8Array(
    await crypto.subtle.sign("RSASSA-PKCS1-v1_5", llave, new TextEncoder().encode(sinFirma)),
  );
  const jwt = `${sinFirma}.${base64url(firma)}`;

  const r = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  if (!r.ok) throw new Error(`Google OAuth respondió ${r.status}: ${await r.text()}`);
  const datos = await r.json();
  tokenCache = { valor: datos.access_token, expira: ahora + Number(datos.expires_in ?? 3600) };
  return tokenCache.valor;
}

// ---------------------------------------------------------------------
// Envío de una notificación
// ---------------------------------------------------------------------
type ResultadoToken = "ok" | "invalido" | "error";

async function enviarAToken(
  cuenta: CuentaServicio,
  token: string,
  n: Notificacion,
  noLeidas: number,
): Promise<{ resultado: ResultadoToken; detalle?: string }> {
  const acceso = await tokenGoogle(cuenta);
  const ruta = !n.pedido_id
    ? "/notificaciones"
    : n.tipo === "pedido_ruta" ? `/seguimiento/${n.pedido_id}` : `/pedidos/${n.pedido_id}`;
  const mensaje = {
    message: {
      token,
      notification: { title: n.titulo, body: n.mensaje },
      // FCM solo acepta strings en "data".
      data: {
        notificacion_id: n.id,
        pedido_id: n.pedido_id ?? "",
        cotizacion_id: n.cotizacion_id ?? "",
        tipo: n.tipo,
        ruta,
      },
      android: {
        priority: "high",
        notification: {
          channel_id: "lavaya_pedidos",
          tag: n.id,
          notification_count: noLeidas,
        },
      },
      apns: {
        headers: { "apns-collapse-id": n.id.substring(0, 64) },
        payload: { aps: { badge: noLeidas, sound: "default" } },
      },
    },
  };

  const r = await fetch(
    `https://fcm.googleapis.com/v1/projects/${cuenta.project_id}/messages:send`,
    {
      method: "POST",
      headers: { Authorization: `Bearer ${acceso}`, "Content-Type": "application/json" },
      body: JSON.stringify(mensaje),
    },
  );
  if (r.ok) return { resultado: "ok" };

  const texto = await r.text();
  // Token vencido, desinstalado o de otro proyecto.
  if (
    r.status === 404 ||
    texto.includes("UNREGISTERED") ||
    (r.status === 400 && texto.includes("registration token")) ||
    texto.includes("SENDER_ID_MISMATCH")
  ) {
    return { resultado: "invalido", detalle: texto.slice(0, 300) };
  }
  return { resultado: "error", detalle: `${r.status}: ${texto.slice(0, 300)}` };
}

async function procesarNotificacion(
  db: SupabaseClient,
  cuenta: CuentaServicio,
  notificacionId: string,
): Promise<string> {
  // Reclamar: solo una ejecución puede pasar de pendiente/error a enviando.
  const { data: reclamadas, error: errReclamo } = await db.rpc("reclamar_notificacion_push", {
    p_id: notificacionId,
    p_max_intentos: MAX_INTENTOS,
  });
  if (errReclamo) throw errReclamo;
  const n = (reclamadas as Notificacion[] | null)?.[0];
  if (!n) return "omitida (ya enviada, en curso o sin reintentos)";

  const { data: dispositivos, error: errDisp } = await db
    .from("dispositivos")
    .select("id, token_fcm")
    .eq("usuario_id", n.usuario_id)
    .eq("activo", true);
  if (errDisp) throw errDisp;

  if (!dispositivos || dispositivos.length === 0) {
    await db.from("notificaciones").update({ push_estado: "sin_dispositivos" }).eq("id", n.id);
    return "sin_dispositivos";
  }

  const { count } = await db
    .from("notificaciones")
    .select("id", { count: "exact", head: true })
    .eq("usuario_id", n.usuario_id)
    .eq("leida", false);

  let enviados = 0;
  let invalidos = 0;
  for (const d of dispositivos) {
    try {
      const { resultado, detalle } = await enviarAToken(cuenta, d.token_fcm, n, count ?? 0);
      if (resultado === "ok") {
        enviados++;
      } else if (resultado === "invalido") {
        invalidos++;
        await db.from("dispositivos").update({ activo: false, ultimo_error: detalle }).eq("id", d.id);
      } else {
        await db.from("dispositivos").update({ ultimo_error: detalle }).eq("id", d.id);
      }
    } catch (e) {
      console.error("Error enviando a un dispositivo", e);
    }
  }

  const estado = enviados > 0
    ? "enviada"
    : invalidos === dispositivos.length
    ? "sin_dispositivos"
    : "error";
  await db.from("notificaciones").update({
    push_estado: estado,
    push_enviada_en: enviados > 0 ? new Date().toISOString() : null,
  }).eq("id", n.id);
  return `${estado} (${enviados}/${dispositivos.length})`;
}

// ---------------------------------------------------------------------
// Punto de entrada
// ---------------------------------------------------------------------
Deno.serve(async (req) => {
  if (req.method !== "POST") return respuesta({ error: "Método no permitido" }, 405);

  const secreto = Deno.env.get("PUSH_WEBHOOK_SECRET") ?? "";
  const recibido = req.headers.get("x-push-secret") ?? "";
  if (!secreto || !igualesSeguro(secreto, recibido)) {
    return respuesta({ error: "No autorizado" }, 401);
  }

  let cuerpo: { notificacion_id?: string; procesar_pendientes?: boolean };
  try {
    cuerpo = await req.json();
  } catch {
    return respuesta({ error: "JSON inválido" }, 400);
  }

  const db = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false, autoRefreshToken: false } },
  );

  let cuenta: CuentaServicio;
  try {
    cuenta = leerCuentaServicio();
  } catch (e) {
    console.error(e);
    return respuesta({ error: (e as Error).message }, 500);
  }

  try {
    if (cuerpo.notificacion_id) {
      const r = await procesarNotificacion(db, cuenta, cuerpo.notificacion_id);
      return respuesta({ ok: true, resultado: r });
    }
    if (cuerpo.procesar_pendientes) {
      const { data } = await db
        .from("notificaciones")
        .select("id")
        .in("push_estado", ["pendiente", "error", "enviando"])
        .lt("push_intentos", MAX_INTENTOS)
        .gte("fecha_creacion", new Date(Date.now() - 24 * 3600 * 1000).toISOString())
        .order("fecha_creacion")
        .limit(100);
      const resultados: Record<string, string> = {};
      for (const fila of data ?? []) {
        resultados[fila.id] = await procesarNotificacion(db, cuenta, fila.id);
      }
      return respuesta({ ok: true, procesadas: Object.keys(resultados).length, resultados });
    }
    return respuesta({ error: "Falta notificacion_id o procesar_pendientes" }, 400);
  } catch (e) {
    console.error(e);
    return respuesta({ error: (e as Error).message ?? "Error interno" }, 500);
  }
});
