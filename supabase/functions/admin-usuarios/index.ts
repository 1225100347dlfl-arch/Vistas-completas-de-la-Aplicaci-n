// =====================================================================
// Edge Function: admin-usuarios
//
// Operaciones de administración que requieren la clave service_role y por
// eso NO pueden hacerse desde la app:
//   - crear un usuario (alta por administración, con contraseña temporal)
//   - cambiar el correo de un usuario
//
// Seguridad: se comprueba que quien llama sea administrador activo (RPC
// es_admin con el JWT del propio usuario, la misma regla que la base).
//
// Cuerpo:
//   {"accion": "crear", "correo": "...", "password": "...", "nombre": "...",
//    "apellidos": "...", "telefono": "4181234567", "rol_id": 2}
//   {"accion": "cambiar_correo", "usuario_id": "...", "correo": "..."}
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

const RE_CORREO = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return respuesta({ error: "Método no permitido" }, 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
  const servicio = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const autorizacion = req.headers.get("Authorization") ?? "";

  // 1) ¿Quién llama? Se usa su propio JWT para preguntar a la base.
  const comoUsuario = createClient(url, anon, {
    global: { headers: { Authorization: autorizacion } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: esAdmin, error: errAdmin } = await comoUsuario.rpc("es_admin");
  if (errAdmin || esAdmin !== true) {
    return respuesta({ error: "Solo un administrador activo puede hacer esta operación." }, 403);
  }

  let cuerpo: Record<string, unknown>;
  try {
    cuerpo = await req.json();
  } catch {
    return respuesta({ error: "JSON inválido" }, 400);
  }

  const admin = createClient(url, servicio, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    switch (cuerpo.accion) {
      case "crear": {
        const correo = String(cuerpo.correo ?? "").trim().toLowerCase();
        const password = String(cuerpo.password ?? "");
        const nombre = String(cuerpo.nombre ?? "").trim();
        const apellidos = String(cuerpo.apellidos ?? "").trim();
        const telefono = String(cuerpo.telefono ?? "").replace(/\D/g, "");
        const rolId = Number(cuerpo.rol_id);

        if (!RE_CORREO.test(correo)) return respuesta({ error: "Correo inválido." }, 400);
        if (password.length < 8) {
          return respuesta({ error: "La contraseña temporal debe tener al menos 8 caracteres." }, 400);
        }
        if (nombre.length < 2) return respuesta({ error: "Escribe el nombre." }, 400);
        if (telefono && telefono.length !== 10) {
          return respuesta({ error: "El teléfono debe tener 10 dígitos." }, 400);
        }
        const { data: rol } = await admin.from("roles").select("id, activo").eq("id", rolId).maybeSingle();
        if (!rol || !rol.activo) return respuesta({ error: "El rol elegido no existe o está inactivo." }, 400);

        // El trigger de la base crea el perfil con rol Cliente...
        const { data: creado, error: errCrear } = await admin.auth.admin.createUser({
          email: correo,
          password,
          email_confirm: true,
          user_metadata: { nombre, apellidos, telefono: telefono || null, creado_por_admin: true },
        });
        if (errCrear || !creado.user) {
          const msg = errCrear?.message ?? "No se pudo crear el usuario.";
          return respuesta({
            error: msg.toLowerCase().includes("already") ? "Ya existe una cuenta con ese correo." : msg,
          }, 400);
        }

        // ...y aquí se asigna el rol elegido por el administrador.
        const { error: errRol } = await admin.from("perfiles")
          .update({ rol_id: rolId, telefono: telefono || null })
          .eq("id", creado.user.id);
        if (errRol) {
          await admin.auth.admin.deleteUser(creado.user.id);
          return respuesta({ error: `No se pudo asignar el rol: ${errRol.message}` }, 400);
        }
        return respuesta({ ok: true, usuario_id: creado.user.id });
      }

      case "cambiar_correo": {
        const usuarioId = String(cuerpo.usuario_id ?? "");
        const correo = String(cuerpo.correo ?? "").trim().toLowerCase();
        if (!RE_CORREO.test(correo)) return respuesta({ error: "Correo inválido." }, 400);
        const { error } = await admin.auth.admin.updateUserById(usuarioId, {
          email: correo,
          email_confirm: true,
        });
        if (error) return respuesta({ error: error.message }, 400);
        return respuesta({ ok: true }); // el trigger sincroniza perfiles.correo
      }

      default:
        return respuesta({ error: "Acción no reconocida." }, 400);
    }
  } catch (e) {
    console.error(e);
    return respuesta({ error: "Error interno." }, 500);
  }
});
