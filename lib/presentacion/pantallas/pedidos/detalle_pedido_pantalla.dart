import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/formato.dart';
import '../../../core/tema/tema.dart';
import '../../../core/validadores.dart';
import '../../../dominio/entidades/cotizacion.dart';
import '../../../dominio/entidades/pago.dart';
import '../../../dominio/entidades/pedido.dart';
import '../../../dominio/entidades/perfil.dart';
import '../../../dominio/entidades/servicio.dart';
import '../../../dominio/reglas/estados_pedido.dart';
import '../../../dominio/reglas/nivel_rol.dart';
import '../../componentes/componentes.dart';
import '../../componentes/estrellas.dart';
import '../../componentes/evidencias.dart';
import '../../../servicios/servicio_camara.dart';
import '../../componentes/seguimiento_pedido.dart';
import '../../../servicios/comprobante_pedido.dart';
import '../../proveedores/base.dart';
import '../../proveedores/datos.dart';
import '../../proveedores/sesion.dart';
import '../../../core/tema/iconos.dart';

/// Detalle de un pedido: estado, seguimiento, pagos, evidencias, código de entrega y calificación.
class DetallePedidoPantalla extends ConsumerWidget {
  /// Crea una instancia de [DetallePedidoPantalla].
  const DetallePedidoPantalla({super.key, required this.pedidoId});
  /// Identificador de pedido.
  final String pedidoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(pedidoProvider(pedidoId));
    final perfil = ref.watch(perfilActualProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(valor.maybeWhen(data: (p) => 'Pedido ${Formato.numeroPedido(p.numero)}', orElse: () => 'Pedido')),
      ),
      body: VistaAsync(
        valor: valor,
        alReintentar: () => ref.invalidate(pedidoProvider(pedidoId)),
        datos: (pedido) => perfil == null ? const VistaCargando() : _Contenido(pedido: pedido, perfil: perfil),
      ),
    );
  }
}

class _Contenido extends ConsumerWidget {
  const _Contenido({required this.pedido, required this.perfil});
  final Pedido pedido;
  final Perfil perfil;

  bool get _esDueno => pedido.clienteId == perfil.id;
  bool get _esAdmin => perfil.nivel == NivelRol.administrador;
  bool get _esPersonal => perfil.nivel.esPersonal;

  /// Empleado asignado o administrador.
  bool get _puedeOperar => _esAdmin || (_esPersonal && pedido.empleadoId == perfil.id);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historial = ref.watch(historialProvider(pedido.id));
    final amplia = context.esPantallaAmplia;

    final columnaPrincipal = <Widget>[
      _Resumen(pedido: pedido, mostrarCliente: _esPersonal),
      const SizedBox(height: 12),
      _Acciones(pedido: pedido, perfil: perfil, esDueno: _esDueno, puedeOperar: _puedeOperar),
      const SizedBox(height: 12),
      _Servicios(pedido: pedido),
      const SizedBox(height: 12),
      _Cotizaciones(pedido: pedido, esDueno: _esDueno, puedeCotizar: _puedeOperar && perfil.puede(Permiso.cotizar)),
      const SizedBox(height: 12),
      if (pedido.estado != EstadoPedido.borrador) ...[
        _Pago(pedido: pedido, esDueno: _esDueno, puedeOperar: _puedeOperar),
        const SizedBox(height: 12),
      ],
      _Archivos(pedido: pedido, perfil: perfil, esDueno: _esDueno, puedeOperar: _puedeOperar),
    ];
    // Al entregarse, la calificación va hasta arriba para que el cliente la vea
    // sin tener que bajar por toda la pantalla.
    // Código de entrega (solo el cliente) y evidencias del repartidor.
    final codigo = _esDueno && pedido.requiereEntrega &&
            (pedido.estado == EstadoPedido.listo || pedido.estado == EstadoPedido.enCamino)
        ? TarjetaCodigoEntrega(
            key: ValueKey('codigo-${pedido.id}'),
            pedidoId: pedido.id,
            enCamino: pedido.estado == EstadoPedido.enCamino,
          )
        : null;
    final evidencias = pedido.requiereEntrega ? TarjetaEvidencias(pedidoId: pedido.id) : null;
    final calificacion = pedido.estado == EstadoPedido.entregado && (_esDueno || _esPersonal)
        ? _Calificacion(key: ValueKey('calificacion-${pedido.id}'), pedido: pedido, esDueno: _esDueno)
        : null;
    final columnaLateral = <Widget>[
      historial.when(
        skipLoadingOnRefresh: true,
        skipLoadingOnReload: true,
        loading: () => const Tarjeta(child: VistaCargando()),
        error: (e, _) => Tarjeta(child: VistaError(error: e)),
        data: (h) => LineaProgresoPedido(pedido: pedido, historial: h),
      ),
      const SizedBox(height: 12),
      if (!pedido.estado.esFinal && pedido.estado != EstadoPedido.borrador) ...[
        _Estimacion(pedidoId: pedido.id, confirmada: pedido.fechaEntregaConfirmada),
        const SizedBox(height: 12),
      ],
      if (pedido.estado != EstadoPedido.borrador) ...[
        _Mensajes(pedido: pedido, perfil: perfil),
        const SizedBox(height: 12),
      ],
      _Historial(valor: historial),
    ];

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(pedidoProvider(pedido.id));
        ref.invalidate(historialProvider(pedido.id));
        ref.invalidate(cotizacionesPedidoProvider(pedido.id));
        ref.invalidate(archivosProvider(pedido.id));
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          Centrado(
            anchoMaximo: 1200,
            child: amplia
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(flex: 3, child: Column(children: columnaPrincipal)),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 2,
                      child: Column(children: [
                        if (codigo != null) codigo,
                        if (calificacion != null) ...[calificacion, const SizedBox(height: 12)],
                        if (evidencias != null) evidencias,
                        ...columnaLateral,
                      ]),
                    ),
                  ])
                : Column(children: [
                    columnaPrincipal[0],
                    const SizedBox(height: 12),
                    if (codigo != null) codigo,
                    if (calificacion != null) ...[calificacion, const SizedBox(height: 12)],
                    if (evidencias != null) evidencias,
                    columnaPrincipal[2],
                    const SizedBox(height: 12),
                    columnaLateral[0],
                    const SizedBox(height: 12),
                    ...columnaPrincipal.sublist(4),
                    const SizedBox(height: 12),
                    ...columnaLateral.sublist(2),
                  ]),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Resumen
// ---------------------------------------------------------------------
class _Resumen extends StatelessWidget {
  const _Resumen({required this.pedido, required this.mostrarCliente});
  final Pedido pedido;
  final bool mostrarCliente;

  @override
  Widget build(BuildContext context) {
    final p = pedido;
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(Formato.numeroPedido(p.numero), style: context.textos.headlineSmall),
          const SizedBox(width: 10),
          ChipPrioridad(p.prioridad),
          const Spacer(),
          ChipEstado(p.estado),
        ]),
        const SizedBox(height: 10),
        FilaDato('Creado', Formato.fechaHora(p.fechaCreacion), icono: Ic.schedule),
        if (p.fechaEnvio != null) FilaDato('Enviado', Formato.fechaHora(p.fechaEnvio), icono: Ic.send),
        FilaDato('Fecha deseada', p.fechaEntregaDeseada == null ? 'Sin fecha' : Formato.fecha(p.fechaEntregaDeseada),
            icono: Ic.event),
        FilaDato(
          'Entrega confirmada',
          p.fechaEntregaConfirmada == null ? 'Pendiente de confirmación' : Formato.diaSemana(p.fechaEntregaConfirmada),
          icono: Ic.eventAvailable,
        ),
        if (mostrarCliente && p.clienteNombre != null)
          FilaDato('Cliente', '${p.clienteNombre}${p.clienteTelefono == null ? '' : ' · ${p.clienteTelefono}'}',
              icono: Ic.personOutline),
        if (mostrarCliente)
          FilaDato('Responsable', p.empleadoNombre ?? 'Sin asignar', icono: Ic.assignmentInd),
        FilaDato('Modalidad', p.requiereEntrega ? 'Recolección y entrega a domicilio' : 'En sucursal',
            icono: Ic.localShipping),
        if (p.requiereEntrega) ...[
          FilaDato('Dirección', p.direccionEntrega ?? 'A domicilio', icono: Ic.place),
          FilaDato('Recolección', p.fechaRecoleccion == null ? 'Por programar' : Formato.fechaHora(p.fechaRecoleccion),
              icono: Ic.twoWheeler),
          if (p.notasRepartidor != null)
            FilaDato('Notas al repartidor', p.notasRepartidor!, icono: Ic.stickyNote2),
          if (mostrarCliente)
            FilaDato('Repartidor', p.repartidorNombre ?? 'Sin asignar', icono: Ic.deliveryDining),
        ],
        if (p.comentarios != null) FilaDato('Comentarios', p.comentarios!, icono: Ic.notes),
        if (p.tieneTotalAprobado)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => ejecutarConAviso(context, () => const ComprobantePedido().compartir(p)),
              icon: const Icon(Ic.pictureAsPdf),
              label: const Text('Comprobante PDF'),
            ),
          ),
        if (p.estado.enRuta)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: FilledButton.icon(
              onPressed: () => context.push('/seguimiento/${p.id}'),
              icon: const Icon(Ic.map),
              label: Text(p.estado == EstadoPedido.enCamino ? 'Ver al repartidor en camino' : 'Ver al repartidor en el mapa'),
            ),
          ),
        const Divider(height: 24),
        if (p.precioEstimado != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Text('Precio estimado', style: context.textos.bodyLarge),
              const Spacer(),
              Text(Formato.dinero(p.precioEstimado), style: context.textos.titleSmall),
            ]),
          ),
        Row(children: [
          Text('Precio final', style: context.textos.titleMedium),
          const Spacer(),
          Text(
            p.tieneTotalAprobado ? Formato.dinero(p.total) : 'Por confirmar',
            style: context.textos.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              color: p.tieneTotalAprobado ? context.colores.exito : context.colores.neutro,
            ),
          ),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------------
// Acciones según rol y estado
// ---------------------------------------------------------------------
class _Acciones extends ConsumerWidget {
  const _Acciones({required this.pedido, required this.perfil, required this.esDueno, required this.puedeOperar});
  final Pedido pedido;
  final Perfil perfil;
  final bool esDueno;
  final bool puedeOperar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(pedidosRepoProvider);
    final p = pedido;
    final nivel = perfil.nivel;
    final esAdmin = nivel == NivelRol.administrador;
    final avances = p.estado.avancesPara(
      nivel,
      aDomicilio: p.requiereEntrega,
      tieneRepartidor: p.repartidorId != null,
      cotizacionAceptada: p.tieneTotalAprobado,
    );
    final empleadoPuedeTomar = nivel == NivelRol.empleado && p.estado == EstadoPedido.recibido && p.empleadoId == null;
    final sinResponsable = nivel == NivelRol.empleado && p.empleadoId == null && p.estado.activo && !empleadoPuedeTomar;
    final botones = <Widget>[];

    void refrescar() => ref.invalidate(pedidoProvider(p.id));

    // Cliente
    if (esDueno && p.estado == EstadoPedido.borrador) {
      botones.add(BotonAccion(
        texto: 'Continuar borrador',
        icono: Ic.edit,
        alPresionar: () async => context.go('/pedidos/nuevo?borrador=${p.id}'),
      ));
      botones.add(BotonAccion(
        texto: 'Eliminar borrador',
        icono: Ic.deleteOutline,
        estilo: EstiloBoton.contorno,
        color: context.colores.peligro,
        alPresionar: () async {
          final ok = await confirmar(context,
              titulo: 'Eliminar borrador', mensaje: 'Se borrarán el borrador y sus archivos.', aceptar: 'Eliminar', peligroso: true);
          if (!ok || !context.mounted) return;
          final hecho = await ejecutarConAviso(context, () => repo.eliminarBorrador(p.id), exito: 'Borrador eliminado');
          if (hecho && context.mounted) context.go('/pedidos');
        },
      ));
    }
    if (esDueno && p.estado != EstadoPedido.borrador) {
      botones.add(BotonAccion(
        texto: 'Repetir pedido',
        icono: Ic.replay,
        estilo: EstiloBoton.tonal,
        alPresionar: () async {
          try {
            final r = await repo.repetir(p.id);
            if (!context.mounted) return;
            if (r.omitidos.isNotEmpty) {
              mostrarError(context, 'No se copiaron (ya no están disponibles): ${r.omitidos.join(', ')}');
            } else {
              mostrarExito(context, 'Creamos un borrador con los mismos servicios');
            }
            context.go('/pedidos/nuevo?borrador=${r.pedidoId}');
          } catch (e) {
            if (context.mounted) mostrarError(context, e);
          }
        },
      ));
    }

    // Personal
    if (sinResponsable) {
      botones.add(BotonAccion(
        texto: 'Tomar este pedido',
        icono: Ic.assignmentInd,
        alPresionar: () async {
          await ejecutarConAviso(context, () => ref.read(repartoRepoProvider).tomarPedido(p.id),
              exito: 'Ahora eres responsable del pedido.');
          refrescar();
        },
      ));
    }
    if ((puedeOperar || empleadoPuedeTomar) && perfil.puede(Permiso.cambiarEstadoPedido)) {
      for (final destino in avances) {
        final texto = p.estado.textoHacia(destino);
        botones.add(BotonAccion(
          texto: empleadoPuedeTomar && destino == EstadoPedido.enRevision ? 'Tomar y revisar' : texto,
          icono: estiloEstado(context, destino).icono,
          estilo: destino.enRuta ? EstiloBoton.tonal : EstiloBoton.relleno,
          alPresionar: () async {
            final ok = await confirmar(context,
                titulo: texto, mensaje: 'El pedido pasará a "${destino.etiqueta}" y se notificará al cliente.');
            if (!ok || !context.mounted) return;
            await ejecutarConAviso(context, () => repo.cambiarEstado(p.id, destino),
                exito: 'Pedido actualizado: ${destino.etiqueta}');
            refrescar();
          },
        ));
      }
    }
    final enRuta = p.estado.enRuta;
    if (p.requiereEntrega &&
        p.estado.activo &&
        perfil.puede(Permiso.asignarRepartidor) &&
        (!enRuta || esAdmin)) {
      botones.add(BotonAccion(
        texto: p.repartidorId == null ? 'Asignar repartidor' : 'Cambiar repartidor (${p.repartidorNombre ?? 'asignado'})',
        icono: Ic.deliveryDining,
        estilo: p.repartidorId == null ? EstiloBoton.relleno : EstiloBoton.contorno,
        alPresionar: () async {
          final elegido = await showModalBottomSheet<String>(
            context: context,
            builder: (_) => _SelectorRepartidor(actual: p.repartidorId),
          );
          if (elegido == null || !context.mounted) return;
          await ejecutarConAviso(
            context,
            () => ref.read(repartoRepoProvider).asignarRepartidor(p.id, elegido.isEmpty ? null : elegido),
            exito: elegido.isEmpty ? 'Se quitó el repartidor.' : 'Repartidor asignado. Le avisamos.',
          );
          refrescar();
        },
      ));
    }
    if (p.requiereEntrega &&
        (puedeOperar || esAdmin) &&
        const {EstadoPedido.recibido, EstadoPedido.enRevision, EstadoPedido.cotizado, EstadoPedido.confirmado}
            .contains(p.estado)) {
      botones.add(BotonAccion(
        texto: 'Reprogramar recolección',
        icono: Ic.editCalendar,
        estilo: EstiloBoton.contorno,
        alPresionar: () async {
          final ahora = DateTime.now();
          final base = p.fechaRecoleccion?.toLocal() ?? ahora.add(const Duration(hours: 2));
          final dia = await showDatePicker(
            context: context,
            firstDate: DateTime(ahora.year, ahora.month, ahora.day),
            lastDate: ahora.add(const Duration(days: 60)),
            initialDate: base.isBefore(ahora) ? ahora : base,
          );
          if (dia == null || !context.mounted) return;
          final hora = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
          if (hora == null || !context.mounted) return;
          final nueva = DateTime(dia.year, dia.month, dia.day, hora.hour, hora.minute);
          await ejecutarConAviso(context, () => ref.read(repartoRepoProvider).reprogramarRecoleccion(p.id, nueva),
              exito: 'Recolección reprogramada. Avisamos al cliente.');
          refrescar();
        },
      ));
    }
    if (puedeOperar && !p.estado.esFinal && p.estado != EstadoPedido.borrador && perfil.puede(Permiso.confirmarFecha)) {
      botones.add(BotonAccion(
        texto: p.fechaEntregaConfirmada == null ? 'Confirmar fecha de entrega' : 'Cambiar fecha de entrega',
        icono: Ic.eventAvailable,
        estilo: EstiloBoton.tonal,
        alPresionar: () async {
          final hoy = DateTime.now();
          final f = await showDatePicker(
            context: context,
            firstDate: DateTime(hoy.year, hoy.month, hoy.day),
            lastDate: hoy.add(const Duration(days: 365)),
            initialDate: p.fechaEntregaConfirmada ?? p.fechaEntregaDeseada ?? hoy.add(const Duration(days: 2)),
          );
          if (f == null || !context.mounted) return;
          await ejecutarConAviso(context, () => repo.confirmarFecha(p.id, f), exito: 'Fecha confirmada. Avisamos al cliente.');
          refrescar();
        },
      ));
    }

    // Administración
    if (esAdmin && !p.estado.esFinal && p.estado != EstadoPedido.borrador) {
      botones.add(Row(children: [
        Expanded(
          child: DropdownButtonFormField<Prioridad>(
            initialValue: p.prioridad,
            decoration: const InputDecoration(labelText: 'Prioridad', prefixIcon: Icon(Ic.flag)),
            items: [for (final pr in Prioridad.values) DropdownMenuItem(value: pr, child: Text(pr.etiqueta))],
            onChanged: (pr) async {
              if (pr == null || pr == p.prioridad) return;
              await ejecutarConAviso(context, () => repo.asignarPrioridad(p.id, pr), exito: 'Prioridad: ${pr.etiqueta}');
              refrescar();
            },
          ),
        ),
      ]));
      botones.add(BotonAccion(
        texto: p.empleadoId == null ? 'Asignar empleado' : 'Reasignar (${p.empleadoNombre ?? 'empleado'})',
        icono: Ic.assignmentInd,
        estilo: EstiloBoton.contorno,
        alPresionar: () async {
          final elegido = await showModalBottomSheet<Perfil>(
            context: context,
            builder: (_) => const _SelectorPersonal(),
          );
          if (elegido == null || !context.mounted) return;
          await ejecutarConAviso(context, () => repo.asignarEmpleado(p.id, elegido.id),
              exito: 'Asignado a ${elegido.nombreCompleto}');
          refrescar();
        },
      ));
    }

    if (p.estado != EstadoPedido.borrador && p.estado.puedeCancelar(nivel, esDueno: esDueno)) {
      botones.add(BotonAccion(
        texto: 'Cancelar pedido',
        icono: Ic.cancel,
        estilo: EstiloBoton.contorno,
        color: context.colores.peligro,
        alPresionar: () async {
          final motivo = await pedirTexto(
            context,
            titulo: 'Cancelar pedido ${Formato.numeroPedido(p.numero)}',
            mensaje: 'Esta acción no se puede deshacer.',
            aceptar: 'Cancelar pedido',
            peligroso: true,
          );
          if (motivo == null || !context.mounted) return;
          await ejecutarConAviso(context, () => repo.cancelar(p.id, motivo), exito: 'Pedido cancelado');
          refrescar();
        },
      ));
    } else if (esDueno && p.estado.activo && !p.estado.clientePuedeCancelar) {
      botones.add(Text(
        p.estado == EstadoPedido.enRecoleccion
            ? 'El repartidor ya va por tu ropa: para cancelar, envíanos un mensaje.'
            : 'Ya aceptaste la cotización: para cancelar, envíanos un mensaje.',
        style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
      ));
    }

    if (botones.isEmpty) return const SizedBox.shrink();
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Acciones', style: context.textos.titleMedium),
        const SizedBox(height: 12),
        for (final b in botones) Padding(padding: const EdgeInsets.only(bottom: 10), child: b),
      ]),
    );
  }
}

/// Devuelve el id elegido, '' para quitar el repartidor, o null si se cancela.
class _SelectorRepartidor extends ConsumerWidget {
  const _SelectorRepartidor({this.actual});
  final String? actual;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(repartidoresProvider);
    return SafeArea(
      child: VistaAsync(
        valor: valor,
        datos: (lista) => lista.isEmpty
            ? const VistaVacia(
                icono: Ic.deliveryDining,
                titulo: 'No hay repartidores',
                mensaje: 'Administración puede dar de alta cuentas con el rol Repartidor.',
              )
            : ListView(shrinkWrap: true, children: [
                const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text('Asignar repartidor')),
                for (final r in lista)
                  ListTile(
                    enabled: r.asignable,
                    leading: const Icon(Ic.deliveryDining),
                    title: Text(r.nombre.isEmpty ? (r.correo ?? 'Repartidor') : r.nombre),
                    subtitle: Text('${r.estadoOperativo.etiqueta} · ${r.serviciosActivos} servicio(s) activo(s)'),
                    trailing: r.id == actual ? const Icon(Ic.check) : null,
                    onTap: r.asignable ? () => Navigator.pop(context, r.id) : null,
                  ),
                if (actual != null)
                  ListTile(
                    leading: const Icon(Ic.personRemove),
                    title: const Text('Quitar repartidor'),
                    onTap: () => Navigator.pop(context, ''),
                  ),
              ]),
      ),
    );
  }
}

class _SelectorPersonal extends ConsumerWidget {
  const _SelectorPersonal();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(personalProvider);
    return SafeArea(
      child: VistaAsync(
        valor: valor,
        datos: (lista) => lista.isEmpty
            ? const VistaVacia(icono: Ic.groupOff, titulo: 'No hay empleados activos')
            : ListView(shrinkWrap: true, children: [
                const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text('Asignar a')),
                for (final p in lista)
                  ListTile(
                    leading: Avatar(p.iniciales, radio: 18),
                    title: Text(p.nombreCompleto),
                    subtitle: Text(p.rol.nombre),
                    onTap: () => Navigator.pop(context, p),
                  ),
              ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Servicios del pedido
// ---------------------------------------------------------------------
class _Servicios extends StatelessWidget {
  const _Servicios({required this.pedido});
  final Pedido pedido;

  @override
  Widget build(BuildContext context) {
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Servicios (${pedido.detalles.length})', style: context.textos.titleMedium),
        const SizedBox(height: 6),
        if (pedido.detalles.isEmpty) const Text('Sin servicios'),
        for (final d in pedido.detalles)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const IconoBurbuja(Ic.localLaundryService, tamano: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(d.servicioNombre, style: context.textos.titleSmall),
                  Text('${Formato.cantidad(d.cantidad)} ${d.unidad}${d.descripcionCorta.isEmpty ? '' : ' · ${d.descripcionCorta}'}'),
                  if (d.especificaciones != null)
                    Text('“${d.especificaciones}”',
                        style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
                ]),
              ),
              if (d.precioUnitarioAprobado != null)
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(Formato.dinero(d.subtotal), style: context.textos.titleSmall),
                  Text('${Formato.dinero(d.precioUnitarioAprobado)} c/u', style: context.textos.bodySmall),
                ]),
            ]),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------
// Estimación
// ---------------------------------------------------------------------
class _Estimacion extends ConsumerWidget {
  const _Estimacion({required this.pedidoId, required this.confirmada});
  final String pedidoId;
  final DateTime? confirmada;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (confirmada != null) return const SizedBox.shrink();
    final valor = ref.watch(estimacionPedidoProvider(pedidoId));
    return Tarjeta(
      child: Row(children: [
        IconoBurbuja(Ic.autoAwesome, color: context.colores.exito),
        const SizedBox(width: 12),
        Expanded(
          child: valor.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => const Text('Fecha estimada no disponible.'),
            data: (e) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Entrega estimada', style: context.textos.titleSmall),
              Text(
                e.estimada ? Formato.diaSemana(e.fecha) : 'Pendiente de confirmación',
                style: context.textos.titleMedium?.copyWith(color: e.estimada ? context.colores.exito : context.colores.neutro),
              ),
              if (e.estimada && e.horasEnCola != null)
                Text(
                  '${e.horasTrabajo?.toStringAsFixed(1)} h de trabajo · ${e.horasEnCola!.toStringAsFixed(1)} h en cola · '
                  '${e.capacidadDiaria?.toStringAsFixed(0)} h/día',
                  style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
                ),
              if (!e.estimada && e.faltan.isNotEmpty)
                Text('Falta: ${e.faltan.join(', ')}', style: context.textos.bodySmall),
            ]),
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------
// Cotizaciones
// ---------------------------------------------------------------------
class _Cotizaciones extends ConsumerWidget {
  const _Cotizaciones({required this.pedido, required this.esDueno, required this.puedeCotizar});
  final Pedido pedido;
  final bool esDueno;
  final bool puedeCotizar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(cotizacionesPedidoProvider(pedido.id));
    final sePuedeCotizar =
        puedeCotizar && (pedido.estado == EstadoPedido.enRevision || pedido.estado == EstadoPedido.cotizado);

    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Cotizaciones', style: context.textos.titleMedium)),
          if (sePuedeCotizar)
            FilledButton.tonalIcon(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => _FormularioCotizacion(pedido: pedido),
              ),
              icon: const Icon(Ic.add),
              label: Text(pedido.estado == EstadoPedido.cotizado ? 'Nueva versión' : 'Crear cotización'),
            ),
        ]),
        const SizedBox(height: 8),
        valor.when(
          skipLoadingOnRefresh: true,
          skipLoadingOnReload: true,
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => VistaError(error: e),
          data: (lista) {
            if (lista.isEmpty) {
              return Text(
                pedido.estado == EstadoPedido.recibido || pedido.estado == EstadoPedido.enRevision
                    ? 'Estamos preparando tu cotización.'
                    : 'Sin cotizaciones.',
                style: TextStyle(color: context.colores.neutro),
              );
            }
            return Column(children: [
              for (final c in lista) _TarjetaCotizacion(cotizacion: c, pedido: pedido, esDueno: esDueno),
            ]);
          },
        ),
      ]),
    );
  }
}

class _TarjetaCotizacion extends ConsumerWidget {
  const _TarjetaCotizacion({required this.cotizacion, required this.pedido, required this.esDueno});
  final Cotizacion cotizacion;
  final Pedido pedido;
  final bool esDueno;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = cotizacion;
    final vigente = c.estado.vigente;
    final repo = ref.read(cotizacionesRepoProvider);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: vigente ? context.colores.atencion : context.tema.dividerColor, width: vigente ? 2 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('Versión ${c.version}', style: context.textos.titleSmall),
          const Spacer(),
          ChipCotizacion(c.estado),
        ]),
        const SizedBox(height: 6),
        Text(Formato.dinero(c.precioEstimado), style: context.textos.headlineSmall),
        Text('Enviada ${Formato.fechaHora(c.fechaCreacion)}${c.responsableNombre == null ? '' : ' por ${c.responsableNombre}'}',
            style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
        if (c.lineas.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final l in c.lineas)
            Builder(builder: (context) {
              final d = pedido.detalles.where((d) => d.id == l.detalleId).firstOrNull;
              return Row(children: [
                Expanded(
                  child: Text(
                    d == null ? 'Servicio' : '${d.servicioNombre} · ${Formato.cantidad(d.cantidad)} × ${Formato.dinero(l.precioUnitario)}',
                    style: context.textos.bodySmall,
                  ),
                ),
                Text(Formato.dinero(l.subtotal), style: context.textos.bodySmall),
              ]);
            }),
        ],
        if (c.observaciones != null) ...[
          const SizedBox(height: 8),
          Text('Observaciones: ${c.observaciones}'),
        ],
        if (c.fechaRespuesta != null) ...[
          const SizedBox(height: 6),
          Text(
            'Respondida ${Formato.fechaHora(c.fechaRespuesta)}${c.comentarioRespuesta == null ? '' : ': “${c.comentarioRespuesta}”'}',
            style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
          ),
        ],
        if (vigente && esDueno && pedido.estado == EstadoPedido.cotizado) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: BotonAccion(
                texto: 'Rechazar',
                estilo: EstiloBoton.contorno,
                color: context.colores.peligro,
                alPresionar: () async {
                  final comentario = await pedirTexto(context,
                      titulo: 'Rechazar cotización',
                      mensaje: 'Cuéntanos por qué para preparar una mejor propuesta.',
                      etiqueta: 'Comentario',
                      aceptar: 'Rechazar',
                      obligatorio: false,
                      peligroso: true);
                  if (comentario == null || !context.mounted) return;
                  await ejecutarConAviso(context, () => repo.responder(c.id, aceptar: false, comentario: comentario),
                      exito: 'Cotización rechazada. Prepararemos una nueva.');
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: BotonAccion(
                texto: 'Aceptar',
                icono: Ic.check,
                alPresionar: () async {
                  final ok = await confirmar(context,
                      titulo: 'Aceptar cotización',
                      mensaje: 'El total del pedido será ${Formato.dinero(c.precioEstimado)}. '
                          'Después de aceptar ya no podrás cancelar desde la app.',
                      aceptar: 'Aceptar');
                  if (!ok || !context.mounted) return;
                  await ejecutarConAviso(context, () => repo.responder(c.id, aceptar: true),
                      exito: '¡Cotización aceptada! Tu pedido quedó confirmado.');
                  ref.invalidate(pedidoProvider(pedido.id));
                },
              ),
            ),
          ]),
        ],
      ]),
    );
  }
}

class _FormularioCotizacion extends ConsumerStatefulWidget {
  const _FormularioCotizacion({required this.pedido});
  final Pedido pedido;

  @override
  ConsumerState<_FormularioCotizacion> createState() => _FormularioCotizacionState();
}

class _FormularioCotizacionState extends ConsumerState<_FormularioCotizacion> {
  final _form = GlobalKey<FormState>();
  final Map<String, TextEditingController> _precios = {};
  final _observaciones = TextEditingController();
  bool _prellenado = false;

  @override
  void initState() {
    super.initState();
    for (final d in widget.pedido.detalles) {
      _precios[d.id] = TextEditingController()..addListener(() => setState(() {}));
    }
    // Precios de referencia del catálogo como punto de partida.
    ref.read(serviciosRepoProvider).listar().then((catalogo) {
      if (mounted) _prellenar(catalogo);
    }).catchError((_) {});
  }

  void _prellenar(List<Servicio> catalogo) {
    if (_prellenado) return;
    _prellenado = true;
    for (final d in widget.pedido.detalles) {
      final ref = catalogo.where((s) => s.id == d.servicioId).firstOrNull?.precioReferencia;
      if (ref != null && _precios[d.id]!.text.isEmpty) _precios[d.id]!.text = ref.toStringAsFixed(2);
    }
  }

  double get _total {
    var t = 0.0;
    for (final d in widget.pedido.detalles) {
      t += d.cantidad * (Validadores.aNumero(_precios[d.id]!.text) ?? 0);
    }
    return t;
  }

  @override
  void dispose() {
    for (final c in _precios.values) {
      c.dispose();
    }
    _observaciones.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (!_form.currentState!.validate()) return;
    final precios = {for (final e in _precios.entries) e.key: Validadores.aNumero(e.value.text)!};
    final ok = await ejecutarConAviso(
      context,
      () => ref.read(cotizacionesRepoProvider).crear(widget.pedido.id, precios, _observaciones.text.trim()),
      exito: 'Cotización enviada al cliente',
    );
    if (ok && mounted) {
      ref.invalidate(pedidoProvider(widget.pedido.id));
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Cotización del pedido ${Formato.numeroPedido(widget.pedido.numero)}', style: context.textos.titleLarge),
            const SizedBox(height: 4),
            Text('Indica el precio unitario de cada servicio. El precio estimado se calcula solo.',
                style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
            const SizedBox(height: 14),
            for (final d in widget.pedido.detalles)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextFormField(
                  controller: _precios[d.id],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  validator: Validadores.precio,
                  decoration: InputDecoration(
                    labelText: '${d.servicioNombre} (${Formato.cantidad(d.cantidad)} ${d.unidad})',
                    prefixText: r'$ ',
                    suffixText: 'por ${d.unidad}',
                  ),
                ),
              ),
            TextFormField(
              controller: _observaciones,
              maxLines: 3,
              maxLength: 1000,
              decoration: const InputDecoration(labelText: 'Observaciones (opcional)'),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Text('Precio estimado', style: context.textos.titleMedium),
              const Spacer(),
              Text(Formato.dinero(_total), style: context.textos.headlineSmall),
            ]),
            const SizedBox(height: 14),
            BotonAccion(texto: 'Crear y enviar cotización', icono: Ic.send, alPresionar: _enviar),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Archivos (bucket privado, URL firmada con vencimiento)
// ---------------------------------------------------------------------
class _Archivos extends ConsumerWidget {
  const _Archivos({required this.pedido, required this.perfil, required this.esDueno, required this.puedeOperar});
  final Pedido pedido;
  final Perfil perfil;
  final bool esDueno;
  final bool puedeOperar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(archivosProvider(pedido.id));
    final repo = ref.read(archivosRepoProvider);
    final puedeSubir = !pedido.estado.esFinal && (esDueno || puedeOperar);
    final esAdmin = perfil.nivel == NivelRol.administrador;
    final puedeBorrar = esAdmin || (esDueno && pedido.estado == EstadoPedido.borrador);

    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Archivos', style: context.textos.titleMedium)),
          if (puedeSubir)
            TextButton.icon(
              onPressed: () async {
                try {
                  final cfg = await ref.read(reportesRepoProvider).configuracion();
                  final sel = await ref.read(servicioArchivosProvider).elegir(cfg);
                  for (final a in sel) {
                    await repo.subir(pedidoId: pedido.id, nombre: a.nombre, bytes: a.bytes, mime: a.mime);
                  }
                  if (sel.isNotEmpty && context.mounted) {
                    mostrarExito(context, 'Archivo(s) adjuntado(s)');
                    ref.invalidate(archivosProvider(pedido.id));
                  }
                } catch (e) {
                  if (context.mounted) mostrarError(context, e);
                }
              },
              icon: const Icon(Ic.uploadFile),
              label: const Text('Adjuntar'),
            ),
        ]),
        valor.when(
          skipLoadingOnRefresh: true,
          skipLoadingOnReload: true,
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => VistaError(error: e),
          data: (lista) => lista.isEmpty
              ? Text('Sin archivos adjuntos.', style: TextStyle(color: context.colores.neutro))
              : Column(children: [
                  for (final a in lista)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: IconoBurbuja(a.esImagen ? Ic.image : Ic.pictureAsPdf, tamano: 38),
                      title: Text(a.nombreOriginal, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${Formato.tamanoArchivo(a.tamanoBytes)} · ${Formato.fechaCorta(a.fechaCarga)}'),
                      onTap: () => ejecutarConAviso(context, () async {
                        final url = await repo.urlDescarga(a.rutaStorage);
                        await ref.read(servicioArchivosProvider).abrirUrl(url);
                      }),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: 'Descargar',
                          icon: const Icon(Ic.download),
                          onPressed: () => ejecutarConAviso(context, () async {
                            final url = await repo.urlDescarga(a.rutaStorage);
                            await ref.read(servicioArchivosProvider).abrirUrl(url);
                          }),
                        ),
                        if (puedeBorrar)
                          IconButton(
                            tooltip: 'Eliminar',
                            icon: Icon(Ic.deleteOutline, color: context.colores.peligro),
                            onPressed: () async {
                              final ok = await confirmar(context,
                                  titulo: 'Eliminar archivo', mensaje: a.nombreOriginal, aceptar: 'Eliminar', peligroso: true);
                              if (!ok || !context.mounted) return;
                              await ejecutarConAviso(context, () => repo.eliminar(a), exito: 'Archivo eliminado');
                              ref.invalidate(archivosProvider(pedido.id));
                            },
                          ),
                      ]),
                    ),
                ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------
// Mensajes
// ---------------------------------------------------------------------
class _Mensajes extends ConsumerStatefulWidget {
  const _Mensajes({required this.pedido, required this.perfil});
  final Pedido pedido;
  final Perfil perfil;

  @override
  ConsumerState<_Mensajes> createState() => _MensajesState();
}

class _MensajesState extends ConsumerState<_Mensajes> {
  final _texto = TextEditingController();
  bool _importante = false;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    final t = _texto.text.trim();
    if (t.isEmpty) return;
    final ok = await ejecutarConAviso(
        context, () => ref.read(pedidosRepoProvider).comentar(widget.pedido.id, t, importante: _importante));
    if (ok && mounted) {
      _texto.clear();
      setState(() => _importante = false);
      ref.invalidate(comentariosProvider(widget.pedido.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final valor = ref.watch(comentariosProvider(widget.pedido.id));
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Mensajes', style: context.textos.titleMedium),
        const SizedBox(height: 8),
        valor.when(
          skipLoadingOnRefresh: true,
          skipLoadingOnReload: true,
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => VistaError(error: e),
          data: (lista) => lista.isEmpty
              ? Text('Sin mensajes. Escríbenos si tienes dudas.', style: TextStyle(color: context.colores.neutro))
              : Column(children: [
                  for (final m in lista)
                    Align(
                      alignment: m.usuarioId == widget.perfil.id ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 420),
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: m.usuarioId == widget.perfil.id ? context.colores.infoSuave : context.colores.neutroSuave,
                          borderRadius: BorderRadius.circular(16),
                          border: m.importante ? Border.all(color: context.colores.atencion, width: 2) : null,
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(
                            '${m.usuarioId == widget.perfil.id ? 'Tú' : (m.usuarioNombre?.isNotEmpty == true ? m.usuarioNombre! : 'Equipo LavaYa')}'
                            '${m.importante ? ' · Importante' : ''}',
                            style: context.textos.labelMedium?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(m.mensaje),
                          const SizedBox(height: 2),
                          Text(Formato.relativo(m.fecha), style: context.textos.labelSmall),
                        ]),
                      ),
                    ),
                ]),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _texto,
          minLines: 1,
          maxLines: 4,
          maxLength: 1000,
          decoration: InputDecoration(
            hintText: 'Escribe un mensaje',
            suffixIcon: IconButton(tooltip: 'Enviar', onPressed: _enviar, icon: const Icon(Ic.send)),
          ),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: _importante,
          onChanged: (v) => setState(() => _importante = v ?? false),
          title: const Text('Marcar como importante'),
          controlAffinity: ListTileControlAffinity.leading,
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------
// Calificación (se conserva de LavaYa)
// ---------------------------------------------------------------------
class _Calificacion extends ConsumerStatefulWidget {
  const _Calificacion({super.key, required this.pedido, required this.esDueno});
  final Pedido pedido;
  final bool esDueno;

  @override
  ConsumerState<_Calificacion> createState() => _CalificacionState();
}

class _CalificacionState extends ConsumerState<_Calificacion> {
  int _estrellas = 0;
  final _elegidas = <String>{};
  final _comentario = TextEditingController();

  @override
  void dispose() {
    _comentario.dispose();
    super.dispose();
  }

  void _cambiarEstrellas(int n) {
    setState(() {
      // Si pasa de buena a mala calificación (o al revés) las etiquetas ya no aplican.
      if ((n >= 4) != (_estrellas >= 4)) _elegidas.clear();
      _estrellas = n;
    });
  }

  Future<void> _enviar() async {
    final ok = await ejecutarConAviso(
      context,
      () => ref.read(pedidosRepoProvider).calificar(
            widget.pedido.id,
            _estrellas,
            componerComentario(_elegidas, _comentario.text),
          ),
      exito: '¡Gracias por tu calificación!',
    );
    if (ok) ref.invalidate(calificacionProvider(widget.pedido.id));
  }

  @override
  Widget build(BuildContext context) {
    final valor = ref.watch(calificacionProvider(widget.pedido.id));
    return Tarjeta(
      child: valor.when(
        skipLoadingOnRefresh: true,
        skipLoadingOnReload: true,
        loading: () => const LinearProgressIndicator(),
        error: (e, _) => VistaError(error: e),
        data: (cal) => AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: cal != null
              ? _CalificacionHecha(key: const ValueKey('hecha'), cal: cal, esDueno: widget.esDueno)
              : !widget.esDueno
                  ? Row(key: const ValueKey('espera'), children: [
                      const EstrellasFijas(0, tamano: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('El cliente todavía no califica este pedido.',
                            style: TextStyle(color: context.colores.neutro)),
                      ),
                    ])
                  : _formulario(context),
        ),
      ),
    );
  }

  Widget _formulario(BuildContext context) {
    final c = context.colores;
    return Column(key: const ValueKey('formulario'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('¿Cómo te fue con tu pedido?', style: context.textos.titleMedium, textAlign: TextAlign.center),
      const SizedBox(height: 2),
      Text('Toca o desliza sobre las estrellas',
          style: context.textos.bodySmall?.copyWith(color: c.neutro), textAlign: TextAlign.center),
      const SizedBox(height: 12),
      Center(child: SelectorEstrellas(valor: _estrellas, alCambiar: _cambiarEstrellas)),
      const SizedBox(height: 6),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        transitionBuilder: (hijo, a) => FadeTransition(
          opacity: a,
          child: ScaleTransition(scale: Tween(begin: 0.85, end: 1.0).animate(a), child: hijo),
        ),
        child: Text(
          '${emojisEstrellas[_estrellas]}  ${etiquetasEstrellas[_estrellas]}',
          key: ValueKey(_estrellas),
          textAlign: TextAlign.center,
          style: context.textos.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
            color: _estrellas == 0 ? c.neutro : (_estrellas >= 4 ? c.exito : c.estrella),
          ),
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: _estrellas == 0
            ? const SizedBox(width: double.infinity)
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SizedBox(height: 14),
                Text(_estrellas >= 4 ? '¿Qué te gustó?' : '¿Qué podemos mejorar?', style: context.textos.labelLarge),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final e in etiquetasPara(_estrellas))
                    FilterChip(
                      label: Text(e),
                      selected: _elegidas.contains(e),
                      showCheckmark: true,
                      onSelected: (v) {
                        HapticFeedback.selectionClick();
                        setState(() => v ? _elegidas.add(e) : _elegidas.remove(e));
                      },
                    ),
                ]),
                const SizedBox(height: 12),
                TextField(
                  controller: _comentario,
                  maxLength: 400,
                  minLines: 2,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Cuéntanos más (opcional)',
                    hintText: 'Tu comentario ayuda a mejorar el servicio',
                  ),
                ),
                const SizedBox(height: 4),
                BotonAccion(texto: 'Enviar calificación', icono: Ic.send, alPresionar: _enviar),
              ]),
      ),
    ]);
  }
}

/// Calificación ya enviada: estrellas, etiqueta y comentario.
class _CalificacionHecha extends StatelessWidget {
  const _CalificacionHecha({super.key, required this.cal, required this.esDueno});
  final Calificacion cal;
  final bool esDueno;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final n = cal.estrellas.clamp(1, 5);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(esDueno ? 'Tu calificación' : 'Calificación del cliente', style: context.textos.titleMedium)),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: c.estrella.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text('$n.0', style: TextStyle(color: c.estrella, fontWeight: FontWeight.w900)),
        ),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        EstrellasFijas(n.toDouble(), tamano: 28),
        const SizedBox(width: 10),
        Expanded(
          child: Text('${emojisEstrellas[n]} ${etiquetasEstrellas[n]}',
              style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        ),
      ]),
      if (cal.comentario != null) ...[
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.neutro.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text('“${cal.comentario}”', style: context.textos.bodyMedium),
        ),
      ],
      const SizedBox(height: 8),
      Text(Formato.fecha(cal.fecha), style: context.textos.bodySmall?.copyWith(color: c.neutro)),
      if (esDueno) ...[
        const SizedBox(height: 4),
        Text('¡Gracias! Tu opinión nos ayuda a mejorar.',
            style: context.textos.bodySmall?.copyWith(color: c.exito, fontWeight: FontWeight.w600)),
      ],
    ]);
  }
}

// ---------------------------------------------------------------------
// Historial de cambios
// ---------------------------------------------------------------------
class _Historial extends StatelessWidget {
  const _Historial({required this.valor});
  final AsyncValue<List<CambioHistorial>> valor;

  @override
  Widget build(BuildContext context) {
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Historial de cambios', style: context.textos.titleMedium),
        const SizedBox(height: 6),
        valor.when(
          skipLoadingOnRefresh: true,
          skipLoadingOnReload: true,
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => VistaError(error: e),
          data: (lista) => Column(children: [
            for (final c in lista.reversed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(estiloEstado(context, c.estadoNuevo).icono, color: estiloEstado(context, c.estadoNuevo).color),
                title: Text(c.estadoAnterior == null
                    ? c.estadoNuevo.etiqueta
                    : '${c.estadoAnterior!.etiqueta} → ${c.estadoNuevo.etiqueta}'),
                subtitle: Text([
                  Formato.fechaHora(c.fecha),
                  if (c.usuarioNombre != null && c.usuarioNombre!.isNotEmpty) c.usuarioNombre!,
                  if (c.comentario != null) c.comentario!,
                ].join(' · ')),
              ),
          ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------
// Pago: método, saldo y pagos. Nada cuenta como pagado sin confirmación.
// ---------------------------------------------------------------------
class _Pago extends ConsumerWidget {
  const _Pago({required this.pedido, required this.esDueno, required this.puedeOperar});
  final Pedido pedido;
  final bool esDueno;
  final bool puedeOperar;

  ({Color color, Color fondo}) _colorCobro(BuildContext context, EstadoCobro e) => switch (e) {
        EstadoCobro.pagado => (color: context.colores.exito, fondo: context.colores.exitoSuave),
        EstadoCobro.porVerificar || EstadoCobro.parcial => (color: context.colores.atencion, fondo: context.colores.atencionSuave),
        EstadoCobro.sinPagar => (color: context.colores.info, fondo: context.colores.infoSuave),
        EstadoCobro.noAplica => (color: context.colores.neutro, fondo: context.colores.neutroSuave),
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = pedido;
    final repo = ref.read(pagosRepoProvider);
    final metodos = ref.watch(metodosPagoProvider(true)).maybeWhen(data: (l) => l, orElse: () => const <MetodoPago>[]);
    final metodo = metodos.where((m) => m.clave == p.metodoPago).firstOrNull;
    final cobro = p.estadoCobro;
    final c = _colorCobro(context, cobro);
    final hayPendiente = p.pagos.any((x) => x.estado == EstadoPago.pendiente);
    final enLinea = metodos.where((m) => m.enLinea && m.activo).firstOrNull;
    final pagoEnLineaEnCurso =
        p.pagos.any((x) => x.estado == EstadoPago.pendiente && x.metodo == (enLinea?.clave ?? 'pago_en_linea'));
    final abierto = !p.estado.esFinal || p.estado == EstadoPedido.entregado;
    final puedeCobrarse = p.tieneTotalAprobado && p.saldo > 0 && p.estado != EstadoPedido.cancelado;
    void refrescar() => ref.invalidate(pedidoProvider(p.id));

    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Pago', style: context.textos.titleMedium)),
          Pildora(cobro.etiqueta, color: c.color, fondo: c.fondo, icono: Ic.payments),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: FilaDato('Método', metodo?.nombre ?? MetodoPago.nombreDe(p.metodoPago), icono: Ic.payments)),
          if (esDueno && !p.estado.esFinal && !p.tienePagoEnCurso)
            TextButton(
              onPressed: () async {
                final nuevo = await showModalBottomSheet<String>(
                  context: context,
                  builder: (_) => SafeArea(
                    child: ListView(shrinkWrap: true, children: [
                      const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text('Cambiar método de pago')),
                      for (final m in metodos)
                        ListTile(
                          title: Text(m.nombre),
                          subtitle: Text(m.descripcion),
                          trailing: m.clave == p.metodoPago ? const Icon(Ic.check) : null,
                          onTap: () => Navigator.pop(context, m.clave),
                        ),
                    ]),
                  ),
                );
                if (nuevo == null || nuevo == p.metodoPago || !context.mounted) return;
                await ejecutarConAviso(context, () => repo.cambiarMetodo(p.id, nuevo), exito: 'Método de pago actualizado');
                refrescar();
              },
              child: const Text('Cambiar'),
            ),
        ]),
        if (!p.tieneTotalAprobado)
          Text(
            p.estado == EstadoPedido.cancelado ? 'Pedido cancelado: no hay nada que pagar.' : 'Podrás pagar cuando aceptes la cotización.',
            style: TextStyle(color: context.colores.neutro),
          )
        else ...[
          const SizedBox(height: 6),
          _ProgresoPago(total: p.total, pagado: p.totalPagado, color: c.color),
        ],

        // Pago con PayPal (si administración lo activó)
        if (esDueno && puedeCobrarse && enLinea != null) ...[
          const SizedBox(height: 8),
          if (pagoEnLineaEnCurso)
            AvisoCaja(
              icono: Ic.hourglassTop,
              color: context.colores.atencion,
              fondo: context.colores.atencionSuave,
              texto: 'PayPal está procesando tu pago. Te avisaremos en cuanto se complete.',
            )
          else ...[
            BotonAccion(
              key: const Key('pagar_en_linea'),
              texto: 'Pagar con PayPal ${Formato.dinero(p.saldo)}',
              icono: Ic.creditCard,
              estilo: p.metodoPago == enLinea.clave ? EstiloBoton.relleno : EstiloBoton.tonal,
              alPresionar: () async {
                try {
                  final url = await repo.iniciarPagoEnLinea(p.id);
                  final abierto = await launchUrl(url, mode: LaunchMode.externalApplication);
                  if (!abierto && context.mounted) {
                    mostrarError(context, 'No se pudo abrir la página de pago.');
                  }
                } catch (e) {
                  if (context.mounted) mostrarError(context, e);
                }
              },
            ),
            const SizedBox(height: 4),
            Text('Pagas con tu cuenta PayPal o con tarjeta en la página segura de PayPal. Al completarse, el pedido se marca pagado solo.',
                style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
          ],
        ],

        // Instrucciones para el cliente según el método
        if (esDueno && puedeCobrarse && metodo != null && !metodo.enLinea) ...[
          const SizedBox(height: 8),
          if (metodo.requiereReferencia && !hayPendiente)
            _DatosTransferencia(
              pedido: p,
              alInformar: () async {
                final ok = await showModalBottomSheet<bool>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => _HojaInformarTransferencia(pedido: p),
                );
                if (ok == true) refrescar();
              },
            )
          else if (metodo.requiereReferencia && hayPendiente)
            AvisoCaja(
              icono: Ic.hourglassTop,
              color: context.colores.atencion,
              fondo: context.colores.atencionSuave,
              texto: 'Estamos verificando tu transferencia. Te avisaremos al confirmarla.',
            )
          else if (metodo.seCobraAlEntregar)
            AvisoCaja(
              icono: Ic.infoOutline,
              color: context.colores.info,
              fondo: context.colores.infoSuave,
              texto: 'Pagas al recibir tu pedido. Nuestro personal registrará tu pago y te llegará la confirmación.',
            ),
        ],

        // Registro de pagos por el personal
        if (puedeOperar && puedeCobrarse && abierto) ...[
          const SizedBox(height: 10),
          BotonAccion(
            texto: 'Registrar pago recibido',
            icono: Ic.pointOfSale,
            estilo: EstiloBoton.tonal,
            alPresionar: () async {
              final r = await showDialog<({String referencia, double monto, String metodo})>(
                context: context,
                builder: (_) => _DialogoRegistroPago(
                  metodos: metodos.where((m) => !m.enLinea).toList(),
                  metodoInicial: p.metodoPago,
                  saldo: p.saldo,
                ),
              );
              if (r == null || !context.mounted) return;
              await ejecutarConAviso(
                context,
                () => repo.registrar(p.id, metodo: r.metodo, monto: r.monto, referencia: r.referencia),
                exito: 'Pago registrado',
              );
              refrescar();
            },
          ),
        ],

        if (p.pagos.isNotEmpty) ...[
          const Divider(height: 24),
          Text('Movimientos', style: context.textos.titleSmall),
          for (final pago in p.pagos.reversed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _FilaPago(
                pago: pago,
                alConfirmar: puedeOperar && pago.estado == EstadoPago.pendiente
                    ? () async {
                        final ok = await confirmar(context,
                            titulo: 'Confirmar pago',
                            mensaje: '¿Verificaste en el banco la transferencia ${pago.referencia ?? ''} por ${Formato.dinero(pago.monto)}?',
                            aceptar: 'Sí, confirmar');
                        if (!ok || !context.mounted) return;
                        await ejecutarConAviso(context, () => repo.confirmar(pago.id), exito: 'Pago confirmado');
                        refrescar();
                      }
                    : null,
                alRechazar: puedeOperar && pago.estado == EstadoPago.pendiente
                    ? () async {
                        final motivo = await pedirTexto(context,
                            titulo: 'Rechazar pago', mensaje: 'El cliente verá el motivo.', aceptar: 'Rechazar', peligroso: true);
                        if (motivo == null || !context.mounted) return;
                        await ejecutarConAviso(context, () => repo.rechazar(pago.id, motivo), exito: 'Pago rechazado');
                        refrescar();
                      }
                    : null,
              ),
            ),
        ],
      ]),
    );
  }
}

class _FilaPago extends StatelessWidget {
  const _FilaPago({required this.pago, this.alConfirmar, this.alRechazar});
  final Pago pago;
  final VoidCallback? alConfirmar;
  final VoidCallback? alRechazar;

  @override
  Widget build(BuildContext context) {
    final (color, fondo) = switch (pago.estado) {
      EstadoPago.confirmado => (context.colores.exito, context.colores.exitoSuave),
      EstadoPago.pendiente => (context.colores.atencion, context.colores.atencionSuave),
      _ => (context.colores.peligro, context.colores.peligroSuave),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: context.tema.dividerColor)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text(Formato.dinero(pago.monto), style: context.textos.titleSmall),
          const SizedBox(width: 8),
          Expanded(child: Text(MetodoPago.nombreDe(pago.metodo), style: context.textos.bodySmall)),
          Pildora(pago.estado.etiqueta, color: color, fondo: fondo),
        ]),
        Text(
          [
            Formato.fechaHora(pago.fechaConfirmacion ?? pago.fechaCreacion),
            if (pago.referencia != null) 'Ref. ${pago.referencia}',
          ].join(' · '),
          style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
        ),
        if (pago.motivoRechazo != null)
          Text('Motivo: ${pago.motivoRechazo}', style: TextStyle(color: context.colores.peligro)),
        if (pago.comprobanteRuta != null) ...[
          const SizedBox(height: 8),
          Row(children: [
            FotoPrivada(pago.comprobanteRuta!, alto: 56, ancho: 56, radio: 10),
            const SizedBox(width: 10),
            Expanded(
              child: Text('Comprobante adjunto · tócalo para ampliarlo',
                  style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
            ),
          ]),
        ],
        if (alConfirmar != null || alRechazar != null) ...[
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: alRechazar,
                style: OutlinedButton.styleFrom(foregroundColor: context.colores.peligro),
                child: const Text('Rechazar'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: FilledButton(onPressed: alConfirmar, child: const Text('Confirmar'))),
          ]),
        ],
      ]),
    );
  }
}

class _DatosTransferencia extends ConsumerWidget {
  const _DatosTransferencia({required this.pedido, required this.alInformar});
  final Pedido pedido;
  final Future<void> Function() alInformar;

  /// CLABE en grupos de 4 para leerla fácil.
  static String _agrupar(String clabe) {
    final limpia = clabe.replaceAll(RegExp(r'\s'), '');
    final grupos = <String>[];
    for (var i = 0; i < limpia.length; i += 4) {
      grupos.add(limpia.substring(i, (i + 4).clamp(0, limpia.length)));
    }
    return grupos.join(' ');
  }

  Future<void> _copiar(BuildContext context, String texto, String que) async {
    await Clipboard.setData(ClipboardData(text: texto));
    HapticFeedback.selectionClick();
    if (context.mounted) mostrarExito(context, '$que copiado');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(configuracionProvider).maybeWhen(data: (c) => c, orElse: () => null);
    final d = cfg?.datosTransferencia;
    final c = context.colores;
    final esquema = context.esquema;
    final concepto = 'LavaYa ${Formato.numeroPedido(pedido.numero)}';
    final monto = pedido.saldo.toStringAsFixed(2);

    Widget fila(IconData icono, String etiqueta, String valor, {String? copiar, bool destacado = false}) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            Icon(icono, size: 18, color: c.neutro),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(etiqueta, style: context.textos.labelSmall?.copyWith(color: c.neutro)),
                SelectableText(
                  valor,
                  style: (destacado ? context.textos.titleMedium : context.textos.bodyLarge)
                      ?.copyWith(fontWeight: destacado ? FontWeight.w900 : FontWeight.w600, letterSpacing: destacado ? 0.6 : null),
                ),
              ]),
            ),
            if (copiar != null)
              IconButton(
                tooltip: 'Copiar $etiqueta',
                icon: const Icon(Ic.copy, size: 20),
                onPressed: () => _copiar(context, copiar, etiqueta),
              ),
          ]),
        );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: esquema.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: esquema.primary.withValues(alpha: 0.18)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          IconoDegradado(Ic.accountBalance, color: esquema.primary, tamano: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Paga por transferencia', style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              Text('1. Transfiere  ·  2. Toma captura  ·  3. Avísanos',
                  style: context.textos.bodySmall?.copyWith(color: c.neutro)),
            ]),
          ),
        ]),
        if (d == null || !d.completos) ...[
          const SizedBox(height: 10),
          const Text('La administración todavía no registra la cuenta bancaria. Escríbenos por mensaje en este pedido.'),
        ] else ...[
          fila(Ic.store, 'Banco', d.banco),
          fila(Ic.person, 'Titular', d.titular, copiar: d.titular),
          fila(Ic.creditCard, 'CLABE', _agrupar(d.clabe), copiar: d.clabe.replaceAll(RegExp(r'\s'), ''), destacado: true),
          fila(Ic.payments, 'Monto', Formato.dinero(pedido.saldo), copiar: monto, destacado: true),
          fila(Ic.receipt, 'Concepto', concepto, copiar: concepto),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Ic.copiado, size: 18),
              label: const Text('Copiar todos los datos'),
              onPressed: () => _copiar(
                context,
                'Banco: ${d.banco}\nTitular: ${d.titular}\nCLABE: ${d.clabe}\nMonto: \$$monto\nConcepto: $concepto',
                'Datos',
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        BotonAccion(texto: 'Ya transferí, avisar y adjuntar comprobante', icono: Ic.send, alPresionar: alInformar),
      ]),
    );
  }
}

/// El cliente avisa su transferencia: referencia, monto y captura.
class _HojaInformarTransferencia extends ConsumerStatefulWidget {
  const _HojaInformarTransferencia({required this.pedido});
  final Pedido pedido;

  @override
  ConsumerState<_HojaInformarTransferencia> createState() => _HojaInformarTransferenciaState();
}

class _HojaInformarTransferenciaState extends ConsumerState<_HojaInformarTransferencia> {
  final _form = GlobalKey<FormState>();
  late final _monto = TextEditingController(text: widget.pedido.saldo.toStringAsFixed(2));
  final _referencia = TextEditingController();
  FotoTomada? _comprobante;
  bool _enviando = false;

  @override
  void dispose() {
    _monto.dispose();
    _referencia.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    final p = widget.pedido;
    try {
      String? ruta;
      if (_comprobante != null) {
        ruta = await ref
            .read(evidenciasRepoProvider)
            .subirFoto(p.id, 'comprobante', _comprobante!.bytes, extension: _comprobante!.extension);
      }
      await ref.read(pagosRepoProvider).informar(
            p.id,
            referencia: _referencia.text.trim(),
            monto: Validadores.aNumero(_monto.text)!,
            comprobante: ruta,
          );
      if (!mounted) return;
      mostrarExito(context, 'Recibimos tu aviso. Confirmaremos el pago al verlo en el banco.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _enviando = false);
        mostrarError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final saldo = widget.pedido.saldo;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Avisar transferencia', style: context.textos.titleLarge),
            const SizedBox(height: 4),
            Text('Con la captura confirmamos tu pago más rápido.',
                style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
            const SizedBox(height: 14),
            SelectorFoto(
              foto: _comprobante,
              alCambiar: (f) => setState(() => _comprobante = f),
              alto: 170,
              titulo: 'Adjunta tu comprobante',
              subtitulo: 'Captura de pantalla de tu app del banco (recomendado).',
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _referencia,
              decoration: const InputDecoration(
                labelText: 'Referencia o clave de rastreo',
                prefixIcon: Icon(Ic.numeral),
              ),
              validator: (v) => (v ?? '').trim().length < 4 ? 'Escribe la referencia (mínimo 4 caracteres)' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _monto,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: InputDecoration(labelText: 'Monto transferido', prefixText: r'$ ', helperText: 'Saldo: ${Formato.dinero(saldo)}'),
              validator: (v) {
                final n = Validadores.aNumero(v);
                if (n == null || n <= 0) return 'Monto no válido';
                if (n > saldo + 0.001) return 'No puede superar el saldo';
                return null;
              },
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: _enviando ? null : _enviar,
              icon: _enviando
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Ic.send),
              label: Text(_enviando ? 'Enviando…' : 'Enviar aviso'),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Barra de avance del pago: cuánto se ha pagado del total aprobado.
class _ProgresoPago extends StatelessWidget {
  const _ProgresoPago({required this.total, required this.pagado, required this.color});
  final double total;
  final double pagado;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final avance = total <= 0 ? 0.0 : (pagado / total).clamp(0.0, 1.0);
    final saldo = (total - pagado).clamp(0, double.infinity);
    final liquidado = saldo < 0.005;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(liquidado ? 'Pagado completo' : 'Por pagar', style: context.textos.labelMedium?.copyWith(color: c.neutro)),
            TweenAnimationBuilder<double>(
              tween: Tween(end: liquidado ? total : saldo.toDouble()),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutCubic,
              builder: (_, v, __) => Text(Formato.dinero(v),
                  style: context.textos.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w900, color: liquidado ? c.exito : null)),
            ),
          ]),
        ),
        Text('Total ${Formato.dinero(total)}', style: context.textos.bodySmall?.copyWith(color: c.neutro)),
      ]),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: avance),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          builder: (_, v, __) => LinearProgressIndicator(
            value: v,
            minHeight: 10,
            backgroundColor: c.neutroSuave,
            color: liquidado ? c.exito : color,
          ),
        ),
      ),
      const SizedBox(height: 4),
      Text('Pagado (confirmado): ${Formato.dinero(pagado)}  ·  ${(avance * 100).round()}%',
          style: context.textos.bodySmall?.copyWith(color: c.neutro)),
    ]);
  }
}

class _DialogoRegistroPago extends StatefulWidget {
  const _DialogoRegistroPago({required this.metodos, required this.metodoInicial, required this.saldo});
  final List<MetodoPago> metodos;
  final String metodoInicial;
  final double saldo;

  @override
  State<_DialogoRegistroPago> createState() => _DialogoRegistroPagoState();
}

class _DialogoRegistroPagoState extends State<_DialogoRegistroPago> {
  final _form = GlobalKey<FormState>();
  late String? _metodo = widget.metodos.any((m) => m.clave == widget.metodoInicial)
      ? widget.metodoInicial
      : (widget.metodos.isEmpty ? null : widget.metodos.first.clave);
  late final _monto = TextEditingController(text: widget.saldo.toStringAsFixed(2));
  final _referencia = TextEditingController();

  @override
  void dispose() {
    _monto.dispose();
    _referencia.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Registrar pago recibido'),
      content: Form(
        key: _form,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Registra solo dinero que ya recibiste o verificaste.',
              style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _metodo,
            decoration: const InputDecoration(labelText: 'Método'),
            items: [for (final m in widget.metodos) DropdownMenuItem(value: m.clave, child: Text(m.nombre))],
            onChanged: (v) => setState(() => _metodo = v),
            validator: (v) => v == null ? 'Elige el método' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _monto,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            decoration: InputDecoration(labelText: 'Monto', prefixText: r'$ ', helperText: 'Saldo: ${Formato.dinero(widget.saldo)}'),
            validator: (v) {
              final n = Validadores.aNumero(v);
              if (n == null || n <= 0) return 'Monto no válido';
              if (n > widget.saldo + 0.001) return 'No puede superar el saldo';
              return null;
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _referencia,
            decoration: const InputDecoration(labelText: 'Referencia / folio de terminal (opcional)'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, (referencia: _referencia.text.trim(), monto: Validadores.aNumero(_monto.text)!, metodo: _metodo!));
          },
          child: const Text('Registrar'),
        ),
      ],
    );
  }
}
