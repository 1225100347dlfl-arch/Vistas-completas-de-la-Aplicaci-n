/// Nivel de permisos de un rol. Los roles personalizados (por ejemplo
/// "Planchador") heredan uno de estos niveles. La base de datos aplica las
/// mismas reglas con es_admin() / es_staff() / es_repartidor(); aquí solo
/// se usan para decidir qué mostrar en la interfaz.
enum NivelRol {
  administrador('administrador', 'Administrador'),
  empleado('empleado', 'Empleado'),
  repartidor('repartidor', 'Repartidor'),
  cliente('cliente', 'Cliente');

  const NivelRol(this.valor, this.etiqueta);
  final String valor;
  final String etiqueta;

  static NivelRol desde(String? v) =>
      NivelRol.values.firstWhere((e) => e.valor == v, orElse: () => NivelRol.cliente);

  /// Personal de sucursal (ve todos los pedidos). El repartidor no lo es:
  /// solo ve los servicios que tiene asignados.
  bool get esPersonal => this == administrador || this == empleado;
}

/// Acción que se puede permitir o negar según el nivel del rol.
enum Permiso {
  crearPedido,
  verTodosLosPedidos,
  cambiarEstadoPedido,
  cotizar,
  asignarPrioridad,
  asignarEmpleado,
  confirmarFecha,
  cancelarCualquierPedido,
  gestionarServicios,
  gestionarUsuarios,
  gestionarRoles,
  verReportes,
  verActividad,
  configurarSistema,
  verCotizaciones,
  asignarRepartidor,
  gestionarRepartidores,
  atenderRutas,
  compartirUbicacion,
}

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
  bool puede(Permiso p) => permisosPorNivel[this]?.contains(p) ?? false;
}
