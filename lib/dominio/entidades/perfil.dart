import '../../core/formato.dart';
import '../reglas/nivel_rol.dart';

/// Rol de usuario (del sistema o personalizado) con su nivel de permisos.
class Rol {
  /// Crea una instancia de [Rol].
  const Rol({
    required this.id,
    required this.nombre,
    required this.nivel,
    this.descripcion,
    this.esSistema = false,
    this.activo = true,
    this.fechaCreacion,
    this.cantidadUsuarios,
  });

  /// Identificador.
  final int id;
  /// Nombre.
  final String nombre;
  /// Descripción.
  final String? descripcion;
  /// Nivel.
  final NivelRol nivel;
  /// Indica si es sistema.
  final bool esSistema;
  /// Indica si está activo.
  final bool activo;
  /// Fecha de creación.
  final DateTime? fechaCreacion;

  /// Solo viene cuando se consulta con el conteo de perfiles.
  final int? cantidadUsuarios;

  /// Indica si está se puede eliminar.
  bool get sePuedeEliminar => !esSistema && (cantidadUsuarios ?? 1) == 0;

  /// Crea una instancia de [Rol] a partir de un mapa (fila de Supabase).
  factory Rol.desdeMapa(Map<String, dynamic> m) {
    final conteo = m['perfiles'];
    int? cantidad;
    if (conteo is List && conteo.isNotEmpty && conteo.first is Map) {
      cantidad = Json.entero((conteo.first as Map)['count']);
    }
    return Rol(
      id: Json.entero(m['id']),
      nombre: Json.texto(m['nombre']),
      descripcion: Json.textoN(m['descripcion']),
      nivel: NivelRol.desde(m['nivel'] as String?),
      esSistema: m['es_sistema'] == true,
      activo: m['activo'] != false,
      fechaCreacion: Json.fecha(m['fecha_creacion']),
      cantidadUsuarios: cantidad,
    );
  }
}

/// Perfil de una persona usuaria: nombre, correo, teléfono, rol y si está activa.
class Perfil {
  /// Crea una instancia de [Perfil].
  const Perfil({
    required this.id,
    required this.nombre,
    required this.apellidos,
    required this.correo,
    required this.rol,
    this.telefono,
    this.activo = true,
    this.fechaRegistro,
    this.disponible = true,
    this.rolSolicitado,
  });

  /// Identificador.
  final String id;
  /// Nombre.
  final String nombre;
  /// Apellidos.
  final String apellidos;
  /// Correo.
  final String correo;
  /// Teléfono.
  final String? telefono;
  /// Rol.
  final Rol rol;
  /// Indica si está activo.
  final bool activo;
  /// Fecha de registro.
  final DateTime? fechaRegistro;

  /// Solo aplica a repartidores (estado operativo).
  final bool disponible;

  /// Tipo de usuario que pidió al registrarse y que administración aún no
  /// aprueba (repartidor o administrador). Mientras tanto es Cliente.
  final NivelRol? rolSolicitado;

  /// Nivel.
  NivelRol get nivel => rol.nivel;
  /// Indica si la persona tiene el permiso [p] (su cuenta y su rol deben estar activos).
  bool puede(Permiso p) => activo && rol.activo && nivel.puede(p);

  /// Nombre completo.
  String get nombreCompleto {
    final t = '$nombre $apellidos'.trim();
    return t.isEmpty ? correo : t;
  }

  /// Iniciales.
  String get iniciales {
    final partes = nombreCompleto.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (partes.isEmpty) return '?';
    if (partes.length == 1) return partes.first.substring(0, 1).toUpperCase();
    return (partes[0].substring(0, 1) + partes[1].substring(0, 1)).toUpperCase();
  }

  /// Espera la consulta `perfiles` con `rol:roles(*)` embebido.
  factory Perfil.desdeMapa(Map<String, dynamic> m) {
    final rolMapa = Json.mapa(m['rol']) ?? Json.mapa(m['roles']);
    return Perfil(
      id: Json.texto(m['id']),
      nombre: Json.texto(m['nombre']),
      apellidos: Json.texto(m['apellidos']),
      correo: Json.texto(m['correo']),
      telefono: Json.textoN(m['telefono']),
      rol: rolMapa != null
          ? Rol.desdeMapa(rolMapa)
          : Rol(id: Json.entero(m['rol_id']), nombre: 'Cliente', nivel: NivelRol.cliente),
      activo: m['estado'] != 'inactivo',
      fechaRegistro: Json.fecha(m['fecha_registro']),
      disponible: m['disponibilidad'] != 'no_disponible',
      rolSolicitado: m['rol_solicitado'] == null ? null : NivelRol.desde(m['rol_solicitado'] as String?),
    );
  }
}

/// Solicitud para ser repartidor o administrador (public.solicitudes_rol()).
class SolicitudRol {
  /// Crea una instancia de [SolicitudRol].
  const SolicitudRol({
    required this.usuarioId,
    required this.nombre,
    required this.correo,
    required this.rolSolicitado,
    this.telefono,
    this.fecha,
  });

  /// Identificador de usuario.
  final String usuarioId;
  /// Nombre.
  final String nombre;
  /// Correo.
  final String correo;
  /// Teléfono.
  final String? telefono;
  /// Rol solicitado.
  final NivelRol rolSolicitado;
  /// Fecha.
  final DateTime? fecha;

  /// Crea una instancia de [SolicitudRol] a partir de un mapa (fila de Supabase).
  factory SolicitudRol.desdeMapa(Map<String, dynamic> m) => SolicitudRol(
        usuarioId: Json.texto(m['id']),
        nombre: Json.texto(m['nombre']),
        correo: Json.texto(m['correo']),
        telefono: Json.textoN(m['telefono']),
        rolSolicitado: NivelRol.desde(m['rol_solicitado'] as String?),
        fecha: Json.fecha(m['fecha']),
      );
}
