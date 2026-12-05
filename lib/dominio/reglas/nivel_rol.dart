/// Nivel de permisos de un rol. Los roles personalizados (por ejemplo
/// "Planchador") heredan uno de estos niveles. La base de datos aplica las
/// mismas reglas con es_admin() / es_staff() / es_repartidor(); aquí solo
/// se usan para decidir qué mostrar en la interfaz.
enum NivelRol {
  /// Administrador.
  administrador('administrador', 'Administrador'),
  /// Empleado.
  empleado('empleado', 'Empleado'),
  /// Repartidor.
  repartidor('repartidor', 'Repartidor'),
  /// Cliente.
  cliente('cliente', 'Cliente');

  const NivelRol(this.valor, this.etiqueta);
  /// Valor que se guarda en la base de datos.
  final String valor;
  /// Texto que se muestra al usuario.
  final String etiqueta;

  /// Convierte el texto guardado en la base de datos en un [NivelRol].
  static NivelRol desde(String? v) =>
      NivelRol.values.firstWhere((e) => e.valor == v, orElse: () => NivelRol.cliente);

  /// Personal de sucursal (ve todos los pedidos). El repartidor no lo es:
  /// solo ve los servicios que tiene asignados.
  bool get esPersonal => this == administrador || this == empleado;
}

/// Acción que se puede permitir o negar según el nivel del rol.
enum Permiso {
  /// Permiso para crear pedido.
  crearPedido,
  /// Permiso para ver todos los pedidos.
  verTodosLosPedidos,
  /// Permiso para cambiar estado pedido.
  cambiarEstadoPedido,
  /// Permiso para cotizar.
  cotizar,
  /// Permiso para asignar prioridad.
  asignarPrioridad,
  /// Permiso para asignar empleado.
  asignarEmpleado,
  /// Permiso para confirmar fecha.
  confirmarFecha,
  /// Permiso para cancelar cualquier pedido.
  cancelarCualquierPedido,
  /// Permiso para gestionar servicios.
  gestionarServicios,
  /// Permiso para gestionar usuarios.
  gestionarUsuarios,
  /// Permiso para gestionar roles.
  gestionarRoles,
  /// Permiso para ver reportes.
  verReportes,
  /// Permiso para ver actividad.
  verActividad,
  /// Permiso para configurar sistema.
  configurarSistema,
  /// Permiso para ver cotizaciones.
  verCotizaciones,
  /// Permiso para asignar repartidor.
  asignarRepartidor,
  /// Permiso para gestionar repartidores.
  gestionarRepartidores,
  /// Permiso para atender rutas.
  atenderRutas,
  /// Permiso para compartir ubicación.
  compartirUbicacion,
}

/// Permisos por nivel.
const Map<NivelRol, Set<Permiso>> permisosPorNivel = {
  NivelRol.administrador: {
    Permiso.verTodosLosPedidos,
    Permiso.cambiarEstadoPedido,
    Permiso.cotizar,
    Permiso.asignarPrioridad,
    Permiso.asignarEmpleado,
    Permiso.confirmarFecha,
    Permiso.cancelarCualquierPedido,
    Permiso.gestionarServicios,
    Permiso.gestionarUsuarios,
    Permiso.gestionarRoles,
    Permiso.verReportes,
    Permiso.verActividad,
    Permiso.configurarSistema,
    Permiso.verCotizaciones,
    Permiso.asignarRepartidor,
    Permiso.gestionarRepartidores,
  },
  NivelRol.empleado: {
    Permiso.verTodosLosPedidos,
    Permiso.cambiarEstadoPedido,
    Permiso.cotizar,
    Permiso.confirmarFecha,
    Permiso.verActividad,
    Permiso.verCotizaciones,
    Permiso.asignarRepartidor,
  },
  NivelRol.repartidor: {
    Permiso.atenderRutas,
    Permiso.compartirUbicacion,
  },
  NivelRol.cliente: {
    Permiso.crearPedido,
    Permiso.verCotizaciones,
    Permiso.verActividad,
  },
};

/// Permisos que tiene cada [NivelRol]. La base de datos repite estas reglas con RLS.
extension PermisosNivel on NivelRol {
  /// Indica si este nivel incluye el permiso [p].
  bool puede(Permiso p) => permisosPorNivel[this]?.contains(p) ?? false;
}
