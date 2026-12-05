import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato.dart';
import '../../../core/tema/tema.dart';
import '../../../dominio/entidades/agenda_satisfaccion.dart';
import '../../componentes/componentes.dart';
import '../../proveedores/datos.dart';
import '../../proveedores/sesion.dart';
import '../../../core/tema/iconos.dart';

/// Agenda de entregas del personal: los próximos 14 días con la carga de
/// trabajo estimada de cada día frente a la capacidad configurada.
class AgendaPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [AgendaPantalla].
  const AgendaPantalla({super.key});

  @override
  ConsumerState<AgendaPantalla> createState() => _AgendaPantallaState();
}

class _AgendaPantallaState extends ConsumerState<AgendaPantalla> {
  late DateTime _desde = _hoy();
  int _seleccionado = 0;
  bool _soloMios = false;

  static DateTime _hoy() {
    final h = DateTime.now();
    return DateTime(h.year, h.month, h.day);
  }

  void _moverSemana(int semanas) => setState(() {
        _desde = _desde.add(Duration(days: 7 * semanas));
        _seleccionado = 0;
      });

  @override
  Widget build(BuildContext context) {
    final valor = ref.watch(agendaProvider(_desde));
    final miId = ref.watch(sesionProvider).usuarioId;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Agenda de entregas'),
        actions: [
          IconButton(tooltip: 'Semana anterior', onPressed: () => _moverSemana(-1), icon: const Icon(Ic.chevronLeft)),
          TextButton(
            onPressed: () => setState(() {
              _desde = _hoy();
              _seleccionado = 0;
            }),
            child: const Text('Hoy'),
          ),
          IconButton(tooltip: 'Semana siguiente', onPressed: () => _moverSemana(1), icon: const Icon(Ic.chevronRight)),
        ],
      ),
      body: VistaAsync(
        valor: valor,
        alReintentar: () => ref.invalidate(agendaProvider(_desde)),
        datos: (agenda) {
          if (agenda.dias.isEmpty) return const VistaVacia(icono: Ic.eventBusy, titulo: 'Sin datos');
          final i = _seleccionado.clamp(0, agenda.dias.length - 1);
          final dia = agenda.dias[i];
          final pedidos = _soloMios ? dia.pedidos.where((p) => p.empleadoId != null && p.empleadoId == miId).toList() : dia.pedidos;
          return Centrado(
            child: Column(children: [
              SizedBox(
                height: 118,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  itemCount: agenda.dias.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, j) => _TarjetaDia(
                    dia: agenda.dias[j],
                    capacidad: agenda.capacidadDiaria,
                    seleccionado: j == i,
                    alTocar: () => setState(() => _seleccionado = j),
                  ),
                ),
              ),
              if (agenda.capacidadDiaria == null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text('Configura la capacidad diaria en Configuración para ver la carga de trabajo.',
                      style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(children: [
                  Expanded(child: Text(Formato.diaSemana(dia.fecha), style: context.textos.titleMedium)),
                  FilterChip(
                    label: const Text('Solo míos'),
                    selected: _soloMios,
                    onSelected: (v) => setState(() => _soloMios = v),
                  ),
                ]),
              ),
              _ResumenCarga(dia: dia, capacidad: agenda.capacidadDiaria),
              Expanded(
                child: pedidos.isEmpty
                    ? const VistaVacia(icono: Ic.eventAvailable, titulo: 'Sin entregas este día')
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        itemCount: pedidos.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, k) {
                          final p = pedidos[k];
                          return Tarjeta(
                            onTap: () => context.push('/pedidos/${p.id}'),
                            padding: const EdgeInsets.all(14),
                            child: Row(children: [
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Row(children: [
                                    Text('#${p.numero}', style: context.textos.titleSmall),
                                    const SizedBox(width: 8),
                                    ChipPrioridad(p.prioridad),
                                  ]),
                                  Text(p.cliente, style: context.textos.bodyMedium),
                                  Text(
                                    '${p.empleado ?? 'Sin responsable'} · ${p.horas.toStringAsFixed(1)} h',
                                    style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
                                  ),
                                ]),
                              ),
                              ChipEstado(p.estado),
                            ]),
                          );
                        },
                      ),
              ),
            ]),
          );
        },
      ),
    );
  }
}

({Color color, Color fondo}) _colorCarga(BuildContext context, NivelCarga c) => switch (c) {
      NivelCarga.libre || NivelCarga.normal => (color: context.colores.exito, fondo: context.colores.exitoSuave),
      NivelCarga.alta => (color: context.colores.atencion, fondo: context.colores.atencionSuave),
      NivelCarga.excedida => (color: context.colores.peligro, fondo: context.colores.peligroSuave),
      NivelCarga.desconocida => (color: context.colores.neutro, fondo: context.colores.neutroSuave),
    };

class _TarjetaDia extends StatelessWidget {
  const _TarjetaDia({required this.dia, required this.capacidad, required this.seleccionado, required this.alTocar});
  final DiaAgenda dia;
  final double? capacidad;
  final bool seleccionado;
  final VoidCallback alTocar;

  static const _dias = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

  @override
  Widget build(BuildContext context) {
    final c = _colorCarga(context, dia.carga(capacidad));
    final o = dia.ocupacion(capacidad);
    final p = context.esquema.primary;
    return Semantics(
      button: true,
      selected: seleccionado,
      label: '${Formato.diaSemana(dia.fecha)}: ${dia.pedidos.length} entregas',
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: alTocar,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 74,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: seleccionado ? p : context.esquema.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: seleccionado ? p : context.tema.dividerColor),
          ),
          child: Column(children: [
            Text(_dias[dia.fecha.weekday - 1],
                style: TextStyle(fontWeight: FontWeight.w700, color: seleccionado ? context.esquema.onPrimary : null)),
            Text('${dia.fecha.day}',
                style: context.textos.titleLarge?.copyWith(color: seleccionado ? context.esquema.onPrimary : null)),
            Text('${dia.pedidos.length} ent.',
                style: TextStyle(fontSize: 11, color: seleccionado ? context.esquema.onPrimary : context.colores.neutro)),
            const Spacer(),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: o == null ? 0 : o.clamp(0.0, 1.0),
                minHeight: 5,
                color: c.color,
                backgroundColor: seleccionado ? Colors.white24 : c.fondo,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _ResumenCarga extends StatelessWidget {
  const _ResumenCarga({required this.dia, required this.capacidad});
  final DiaAgenda dia;
  final double? capacidad;

  @override
  Widget build(BuildContext context) {
    final carga = dia.carga(capacidad);
    final c = _colorCarga(context, carga);
    final texto = switch (carga) {
      NivelCarga.desconocida => '${dia.horas.toStringAsFixed(1)} h de trabajo estimadas',
      NivelCarga.libre => 'Día libre de entregas',
      NivelCarga.normal => '${dia.horas.toStringAsFixed(1)} de ${capacidad!.toStringAsFixed(0)} h · carga normal',
      NivelCarga.alta => '${dia.horas.toStringAsFixed(1)} de ${capacidad!.toStringAsFixed(0)} h · día casi lleno',
      NivelCarga.excedida => '${dia.horas.toStringAsFixed(1)} de ${capacidad!.toStringAsFixed(0)} h · supera la capacidad',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: c.fondo, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(texto, style: TextStyle(color: c.color, fontWeight: FontWeight.w700)),
          if (dia.horasSinDato > 0)
            Text('${dia.horasSinDato} servicio(s) sin tiempo de producción configurado.',
                style: context.textos.bodySmall?.copyWith(color: c.color)),
        ]),
      ),
    );
  }
}
