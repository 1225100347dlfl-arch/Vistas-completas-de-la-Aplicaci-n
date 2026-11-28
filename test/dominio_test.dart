import 'package:flutter_test/flutter_test.dart';
import 'package:lavaya/core/formato.dart';
import 'package:lavaya/core/validadores.dart';
import 'package:lavaya/dominio/entidades/agenda_satisfaccion.dart';
import 'package:lavaya/dominio/entidades/cotizacion.dart';
import 'package:lavaya/dominio/entidades/pago.dart';
import 'package:lavaya/dominio/entidades/pedido.dart';
import 'package:lavaya/dominio/entidades/direccion.dart';
import 'package:lavaya/dominio/entidades/perfil.dart';
import 'package:lavaya/dominio/entidades/reparto.dart';
import 'package:lavaya/dominio/entidades/servicio.dart';
import 'package:lavaya/dominio/entidades/varios.dart';
import 'package:lavaya/dominio/reglas/borrador_pedido.dart';
import 'package:lavaya/dominio/reglas/estados_pedido.dart';
import 'package:lavaya/dominio/reglas/nivel_rol.dart';

const servicioPrueba = Servicio(id: 's1', nombre: 'Solo lavado', descripcion: '', unidad: 'kg', precioReferencia: 28);

/// Reglas de negocio puras (sin Flutter ni red). Replican lo que impone
/// PostgreSQL, que se prueba aparte en supabase/tests.
void main() {
  group('Estados y transiciones', () {
    test('el flujo normal sigue las etapas en orden', () {
      for (var i = 0; i < EstadoPedido.etapas.length - 1; i++) {
        expect(EstadoPedido.etapas[i].puedePasarA(EstadoPedido.etapas[i + 1]), isTrue);
      }
      expect(EstadoPedido.borrador.puedePasarA(EstadoPedido.recibido), isTrue);
    });

    test('no se saltan etapas ni se retrocede (salvo cotización rechazada)', () {
      expect(EstadoPedido.recibido.puedePasarA(EstadoPedido.entregado), isFalse);
      expect(EstadoPedido.enProduccion.puedePasarA(EstadoPedido.recibido), isFalse);
      expect(EstadoPedido.cotizado.puedePasarA(EstadoPedido.enRevision), isTrue);
      expect(EstadoPedido.entregado.puedePasarA(EstadoPedido.cancelado), isFalse);
      expect(EstadoPedido.cancelado.puedePasarA(EstadoPedido.recibido), isFalse);
    });

    test('el cliente cancela solo antes de aceptar la cotización; administración hasta antes de entregar', () {
      expect(EstadoPedido.cotizado.puedeCancelar(NivelRol.cliente, esDueno: true), isTrue);
      expect(EstadoPedido.confirmado.puedeCancelar(NivelRol.cliente, esDueno: true), isFalse);
      expect(EstadoPedido.recibido.puedeCancelar(NivelRol.cliente, esDueno: false), isFalse);
      expect(EstadoPedido.listo.puedeCancelar(NivelRol.administrador, esDueno: false), isTrue);
      expect(EstadoPedido.entregado.puedeCancelar(NivelRol.administrador, esDueno: false), isFalse);
      expect(EstadoPedido.recibido.puedeCancelar(NivelRol.empleado, esDueno: false), isFalse);
    });

    test('avances manuales del personal', () {
      expect(EstadoPedido.recibido.avanceManual, EstadoPedido.enRevision);
      expect(EstadoPedido.confirmado.avanceManual, EstadoPedido.enProduccion);
      expect(EstadoPedido.listo.avanceManual, EstadoPedido.entregado);
      expect(EstadoPedido.enRevision.avanceManual, isNull, reason: 'pasa a cotizado solo al crear la cotización');
      expect(EstadoPedido.cotizado.avanceManual, isNull, reason: 'lo decide el cliente');
    });

    test('siguiente etapa y valores de la base de datos', () {
      expect(EstadoPedido.enProduccion.siguienteEtapa, EstadoPedido.listo);
      expect(EstadoPedido.entregado.siguienteEtapa, isNull);
      expect(EstadoPedido.desde('en_revision'), EstadoPedido.enRevision);
      expect(EstadoCotizacion.desde('aceptada'), EstadoCotizacion.aceptada);
      expect(Prioridad.desde('urgente'), Prioridad.urgente);
    });
  });

  group('Permisos por rol', () {
    test('solo administración gestiona usuarios, roles, servicios, prioridad y reportes', () {
      for (final p in [Permiso.gestionarUsuarios, Permiso.gestionarRoles, Permiso.gestionarServicios, Permiso.asignarPrioridad, Permiso.verReportes]) {
        expect(NivelRol.administrador.puede(p), isTrue);
        expect(NivelRol.empleado.puede(p), isFalse);
        expect(NivelRol.cliente.puede(p), isFalse);
      }
    });

    test('el empleado cotiza y cambia estados; el cliente no', () {
      expect(NivelRol.empleado.puede(Permiso.cotizar), isTrue);
      expect(NivelRol.cliente.puede(Permiso.cotizar), isFalse);
      expect(NivelRol.cliente.puede(Permiso.cambiarEstadoPedido), isFalse);
      expect(NivelRol.cliente.puede(Permiso.crearPedido), isTrue);
    });

    test('un usuario o rol inactivo no tiene permisos', () {
      const rol = Rol(id: 1, nombre: 'Administrador', nivel: NivelRol.administrador);
      const inactivo = Perfil(id: 'x', nombre: 'A', apellidos: 'B', correo: 'a@b.mx', rol: rol, activo: false);
      expect(inactivo.puede(Permiso.gestionarUsuarios), isFalse);
      const rolInactivo = Rol(id: 4, nombre: 'Repartidor', nivel: NivelRol.empleado, activo: false);
      const p = Perfil(id: 'y', nombre: 'A', apellidos: 'B', correo: 'a@b.mx', rol: rolInactivo);
      expect(p.puede(Permiso.cotizar), isFalse);
    });

    test('un rol se elimina solo si no es del sistema y no tiene usuarios', () {
      expect(const Rol(id: 1, nombre: 'Cliente', nivel: NivelRol.cliente, esSistema: true, cantidadUsuarios: 0).sePuedeEliminar, isFalse);
      expect(const Rol(id: 5, nombre: 'Planchador', nivel: NivelRol.empleado, cantidadUsuarios: 2).sePuedeEliminar, isFalse);
      expect(const Rol(id: 5, nombre: 'Planchador', nivel: NivelRol.empleado, cantidadUsuarios: 0).sePuedeEliminar, isTrue);
    });
  });

  group('Validaciones de formularios', () {
    test('correo, teléfono y contraseña', () {
      expect(Validadores.correo('ana@lavaya.mx'), isNull);
      expect(Validadores.correo('ana@'), isNotNull);
      expect(Validadores.telefono('418 123 4567'), isNull);
      expect(Validadores.telefono('12345'), isNotNull);
      expect(Validadores.telefono('', obligatorio: false), isNull);
      expect(Validadores.contrasena('abc'), isNotNull);
      expect(Validadores.contrasena('solotexto'), isNotNull);
      expect(Validadores.contrasena('lavaya2026'), isNull);
      expect(Validadores.confirmar('a', 'b'), isNotNull);
    });

    test('cantidades y precios como en la base de datos', () {
      expect(Validadores.cantidad('0'), isNotNull);
      expect(Validadores.cantidad('-3'), isNotNull);
      expect(Validadores.cantidad('10001'), isNotNull);
      expect(Validadores.cantidad('2,5'), isNull);
      expect(Validadores.precio('-1'), isNotNull);
      expect(Validadores.precio('0'), isNull);
      expect(Validadores.precio('', obligatorio: false), isNull);
      expect(Validadores.codigoPostal('37800'), isNull);
      expect(Validadores.codigoPostal('378'), isNotNull);
    });
  });

  group('Asistente de pedidos (validaciones contextuales)', () {
    final hoy = DateTime(2030, 1, 5);

    test('no permite pedidos sin detalles ni con servicios inactivos o cantidades inválidas', () {
      expect(ValidadorPedido.paso2(const []).single.bloquea, isTrue);
      const inactivo = Servicio(id: 'x', nombre: 'Tintorería', descripcion: '', unidad: 'pieza', activo: false);
      const s = Servicio(id: 's', nombre: 'Lavado', descripcion: '', unidad: 'kg');
      final avisos = ValidadorPedido.paso2(const [
        LineaBorrador(servicio: inactivo, cantidad: 1, material: 'Seda'),
        LineaBorrador(servicio: s, cantidad: 0, material: 'Algodón'),
      ]);
      expect(avisos.where((a) => a.bloquea).length, 2);
    });

    test('exige dirección y recolección si es a domicilio, y rechaza fechas pasadas', () {
      final e = ValidadorPedido.paso1(requiereEntrega: true, direccion: null, fechaDeseada: DateTime(2030, 1, 1), hoy: hoy);
      final errores = e.where((a) => a.bloquea).map((a) => a.mensaje).toList();
      expect(errores.length, 3);
      expect(errores, contains('Elige la fecha y hora de recolección.'));
    });

    test('advierte si la fecha deseada es anterior a la estimada (sin bloquear)', () {
      final e = ValidadorPedido.paso1(
          requiereEntrega: false, direccion: null, fechaDeseada: DateTime(2030, 1, 6), hoy: hoy, fechaEstimada: DateTime(2030, 1, 9));
      expect(e.any((a) => a.nivel == NivelAviso.advertencia), isTrue);
      expect(e.any((a) => a.bloquea), isFalse);
    });

    test('recomienda indicar el material y detecta líneas repetidas', () {
      const s = Servicio(id: 's', nombre: 'Lavado', descripcion: '', unidad: 'kg');
      final avisos = ValidadorPedido.paso2(const [LineaBorrador(servicio: s, cantidad: 2), LineaBorrador(servicio: s, cantidad: 3)]);
      expect(avisos.any((a) => a.nivel == NivelAviso.consejo), isTrue);
      expect(avisos.any((a) => a.nivel == NivelAviso.advertencia), isTrue);
      expect(avisos.any((a) => a.bloquea), isFalse);
    });
  });

  group('Estado de cobro (solo cuentan pagos confirmados)', () {
    Pago pago(double m, EstadoPago e) => Pago(id: '$m$e', pedidoId: 'p', monto: m, estado: e, fechaCreacion: DateTime(2030));

    test('sin cotización aceptada no hay cobro', () {
      expect(EstadoCobro.calcular(total: 0, pagos: const []), EstadoCobro.noAplica);
    });
    test('una transferencia informada no cuenta como pagada', () {
      expect(EstadoCobro.calcular(total: 100, pagos: [pago(100, EstadoPago.pendiente)]), EstadoCobro.porVerificar);
    });
    test('pagos parciales y completos', () {
      expect(EstadoCobro.calcular(total: 100, pagos: [pago(60, EstadoPago.confirmado)]), EstadoCobro.parcial);
      expect(EstadoCobro.calcular(total: 100, pagos: [pago(60, EstadoPago.confirmado), pago(40, EstadoPago.confirmado)]), EstadoCobro.pagado);
      expect(EstadoCobro.calcular(total: 100, pagos: [pago(100, EstadoPago.rechazado)]), EstadoCobro.sinPagar);
    });
    test('el pedido calcula pagado y saldo desde los pagos embebidos', () {
      final p = Pedido.desdeMapa({
        'id': 'p', 'numero_pedido': 1, 'cliente_id': 'c', 'estado': 'listo', 'fecha_creacion': '2030-01-01T00:00:00Z',
        'total': 100, 'metodo_pago': 'transferencia',
        'pagos': [
          {'id': 'a', 'pedido_id': 'p', 'monto': 60, 'estado': 'confirmado', 'fecha_creacion': '2030-01-02T00:00:00Z'},
          {'id': 'b', 'pedido_id': 'p', 'monto': 40, 'estado': 'pendiente', 'fecha_creacion': '2030-01-03T00:00:00Z'},
        ],
      });
      expect(p.metodoPago, 'transferencia');
      expect(p.totalPagado, 60);
      expect(p.saldo, 40);
      expect(p.estadoCobro, EstadoCobro.porVerificar);
      expect(p.tienePagoEnCurso, isTrue);
    });
    test('métodos y datos bancarios', () {
      const t = MetodoPago(clave: 'transferencia', nombre: 'Transferencia', requiereReferencia: true);
      const e = MetodoPago(clave: 'efectivo', nombre: 'Efectivo');
      expect(t.seCobraAlEntregar, isFalse);
      expect(e.seCobraAlEntregar, isTrue);
      expect(MetodoPago.nombreDe('tarjeta_entrega'), 'Tarjeta al entregar');
      expect(const DatosTransferencia(banco: 'BBVA', clabe: '012345678901234567', titular: 'LavaYa').completos, isTrue);
      expect(const DatosTransferencia(banco: 'BBVA', clabe: '123', titular: 'LavaYa').completos, isFalse);
    });
  });

  group('Agenda y satisfacción', () {
    test('carga del día frente a la capacidad', () {
      final a = Agenda.desdeMapa({
        'capacidad_diaria': 16,
        'dias': [
          {'fecha': '2030-01-07', 'horas': 0, 'pedidos': []},
          {'fecha': '2030-01-08', 'horas': 10, 'pedidos': [{'id': 'p', 'numero': 1001, 'estado': 'listo', 'prioridad': 'urgente', 'cliente': 'Carla', 'empleado': ' ', 'empleado_id': null, 'horas': 10}]},
          {'fecha': '2030-01-09', 'horas': 15, 'pedidos': [{'id': 'q', 'numero': 1002, 'estado': 'confirmado', 'prioridad': 'normal', 'cliente': 'Hugo', 'empleado': 'Eli E', 'empleado_id': 'e1', 'horas': 15}]},
          {'fecha': '2030-01-10', 'horas': 20, 'pedidos': [{'id': 'r', 'numero': 1003, 'estado': 'en_produccion', 'prioridad': 'alta', 'cliente': 'Ana', 'horas': 20}]},
        ],
      });
      expect(a.dias[0].carga(a.capacidadDiaria), NivelCarga.libre);
      expect(a.dias[1].carga(a.capacidadDiaria), NivelCarga.normal);
      expect(a.dias[2].carga(a.capacidadDiaria), NivelCarga.alta);
      expect(a.dias[3].carga(a.capacidadDiaria), NivelCarga.excedida);
      expect(a.dias[1].carga(null), NivelCarga.desconocida);
      expect(a.dias[1].pedidos.single.prioridad, Prioridad.urgente);
      expect(a.dias[1].pedidos.single.empleado, isNull);
      expect(a.dias[2].pedidos.single.empleadoId, 'e1');
    });

    test('satisfacción: promedio, distribución y porcentaje de satisfechos', () {
      final s = Satisfaccion.desdeMapa({
        'total': 4, 'promedio': 4.25, 'distribucion': {'1': 0, '2': 0, '3': 1, '4': 1, '5': 2},
        'entregados_sin_calificar': 3,
        'comentarios': [{'numero': 1001, 'cliente': 'Carla', 'estrellas': 5, 'comentario': 'Excelente', 'fecha': '2030-01-02T00:00:00Z'}],
      });
      expect(s.promedio, 4.25);
      expect(s.distribucion[5], 2);
      expect(s.porcentajeSatisfechos, 0.75);
      expect(s.sinCalificar, 3);
      expect(s.comentarios.single.comentario, 'Excelente');
      expect(Satisfaccion.desdeMapa({'total': 0, 'distribucion': null}).porcentajeSatisfechos, isNull);
    });
  });

  group('Lectura de datos de Supabase', () {
    test('pedido con detalles, cliente y empleado embebidos', () {
      final p = Pedido.desdeMapa({
        'id': 'p1',
        'numero_pedido': 1024,
        'cliente_id': 'c1',
        'estado': 'confirmado',
        'prioridad': 'alta',
        'fecha_creacion': '2030-01-01T10:00:00Z',
        'fecha_entrega_confirmada': '2030-01-04',
        'subtotal': 330,
        'total': '330.00',
        'cliente': {'nombre': 'Carla', 'apellidos': 'Uno', 'telefono': '4181234567'},
        'empleado': [
          {'nombre': 'Eli', 'apellidos': 'Empleado'}
        ],
        'detalles': [
          {
            'id': 'd1',
            'servicio_id': 's1',
            'cantidad': 6,
            'precio_unitario_aprobado': 25,
            'subtotal': 150,
            'servicio': {'nombre': 'Solo lavado', 'unidad': 'kg', 'estado_activo': true}
          },
        ],
      });
      expect(p.numero, 1024);
      expect(p.total, 330);
      expect(p.tieneTotalAprobado, isTrue);
      expect(p.clienteNombre, 'Carla Uno');
      expect(p.empleadoNombre, 'Eli Empleado');
      expect(p.detalles.single.servicioNombre, 'Solo lavado');
      expect(p.fechaEntrega, DateTime(2030, 1, 4));
      expect(p.prioridad, Prioridad.alta);
    });

    test('un pedido sin cotización aceptada no muestra total aprobado', () {
      final p = Pedido.desdeMapa(
          {'id': 'p', 'numero_pedido': 1, 'cliente_id': 'c', 'estado': 'cotizado', 'fecha_creacion': '2030-01-01T00:00:00Z', 'total': 0});
      expect(p.tieneTotalAprobado, isFalse);
    });

    test('rol con conteo de usuarios y perfil con rol embebido', () {
      final r = Rol.desdeMapa({'id': 2, 'nombre': 'Empleado', 'nivel': 'empleado', 'es_sistema': true, 'activo': true, 'perfiles': [{'count': 3}]});
      expect(r.cantidadUsuarios, 3);
      final p = Perfil.desdeMapa({
        'id': 'u',
        'nombre': 'Ana',
        'apellidos': 'Pérez López',
        'correo': 'ana@x.mx',
        'estado': 'activo',
        'rol': {'id': 1, 'nombre': 'Administrador', 'nivel': 'administrador'}
      });
      expect(p.nivel, NivelRol.administrador);
      expect(p.iniciales, 'AP');
    });

    test('cotización con folio y estimación pendiente', () {
      final c = Cotizacion.desdeMapa({
        'id': 'q', 'pedido_id': 'p', 'version': 2, 'precio_estimado': 400, 'estado': 'enviada',
        'fecha_creacion': '2030-01-01T00:00:00Z', 'pedido': {'numero_pedido': 1024},
      });
      expect(c.folio, 'C-1024-v2');
      expect(c.estado.vigente, isTrue);
      final e = EstimacionEntrega.desdeMapa({'estado': 'pendiente', 'fecha': null, 'faltan': ['capacidad diaria de producción']});
      expect(e.estimada, isFalse);
      expect(e.faltan, ['capacidad diaria de producción']);
    });

    test('configuración del sistema', () {
      final c = ConfiguracionSistema.desdeFilas([
        {'clave': 'horas_produccion_por_dia', 'valor': 16},
        {'clave': 'dias_laborales', 'valor': [1, 2, 3]},
        {'clave': 'archivos_tamano_max_mb', 'valor': 5},
      ]);
      expect(c.horasPorDia, 16);
      expect(c.diasLaborales, [1, 2, 3]);
      expect(c.tamanoMaxMb, 5);
      expect(c.tiposPermitidos['pdf'], 'application/pdf');
    });

    test('formatos', () {
      expect(Formato.cantidad(6), '6');
      expect(Formato.cantidad(2.5), '2.5');
      expect(Formato.tamanoArchivo(2048), '2 KB');
      expect(Formato.numeroPedido(1024), '#1024');
      expect(Formato.fechaIso(DateTime(2030, 3, 7)), '2030-03-07');
      expect(Formato.relativo(DateTime(2030, 1, 1, 10), ahora: DateTime(2030, 1, 1, 10, 30)), 'hace 30 min');
    });
  });

  group('Recolección y entrega a domicilio', () {
    test('las etapas a domicilio siguen transiciones válidas', () {
      for (final etapas in [EstadoPedido.etapasDomicilio, EstadoPedido.etapasDomicilioCotizado]) {
        for (var i = 0; i < etapas.length - 1; i++) {
          expect(etapas[i].puedePasarA(etapas[i + 1]), isTrue, reason: '${etapas[i]} → ${etapas[i + 1]}');
        }
      }
      expect(EstadoPedido.recibido.puedePasarA(EstadoPedido.enCamino), isFalse);
      expect(EstadoPedido.enCamino.puedePasarA(EstadoPedido.listo), isFalse);
      expect(EstadoPedido.enCamino.puedePasarA(EstadoPedido.cancelado), isTrue);
      expect(EstadoPedido.enRecoleccion.enRuta && EstadoPedido.enCamino.enRuta, isTrue);
      expect(EstadoPedido.listo.enRuta, isFalse);
      expect(EstadoPedido.desde('en_recoleccion'), EstadoPedido.enRecoleccion);
    });

    test('el repartidor solo ve botones de ruta', () {
      List<EstadoPedido> rep(EstadoPedido e, {bool aceptada = false}) =>
          e.avancesPara(NivelRol.repartidor, aDomicilio: true, tieneRepartidor: true, cotizacionAceptada: aceptada);
      expect(rep(EstadoPedido.recibido), [EstadoPedido.enRecoleccion]);
      expect(rep(EstadoPedido.enRecoleccion), [EstadoPedido.enRevision]);
      expect(rep(EstadoPedido.enRecoleccion, aceptada: true), [EstadoPedido.enProduccion]);
      expect(rep(EstadoPedido.listo), [EstadoPedido.enCamino]);
      expect(rep(EstadoPedido.enCamino), [EstadoPedido.entregado]);
      expect(rep(EstadoPedido.enRevision), isEmpty);
      expect(rep(EstadoPedido.enProduccion), isEmpty);
    });

    test('a domicilio con repartidor no se marca entregado sin pasar por "en camino"', () {
      final conRep = EstadoPedido.listo
          .avancesPara(NivelRol.empleado, aDomicilio: true, tieneRepartidor: true, cotizacionAceptada: true);
      expect(conRep, [EstadoPedido.enCamino]);
      final sucursal = EstadoPedido.listo
          .avancesPara(NivelRol.empleado, aDomicilio: false, tieneRepartidor: false, cotizacionAceptada: true);
      expect(sucursal, [EstadoPedido.entregado]);
      final sinRep = EstadoPedido.recibido
          .avancesPara(NivelRol.empleado, aDomicilio: true, tieneRepartidor: false, cotizacionAceptada: false);
      expect(sinRep, [EstadoPedido.enRevision], reason: 'sin repartidor no se inicia la ruta');
      expect(
          EstadoPedido.listo.avancesPara(NivelRol.cliente, aDomicilio: true, tieneRepartidor: true, cotizacionAceptada: true),
          isEmpty);
    });

    test('textos de los botones de ruta', () {
      expect(EstadoPedido.recibido.textoHacia(EstadoPedido.enRecoleccion), 'Iniciar recolección');
      expect(EstadoPedido.listo.textoHacia(EstadoPedido.enCamino), 'Salir a entregar');
      expect(EstadoPedido.enCamino.textoHacia(EstadoPedido.entregado), 'Confirmar entrega');
    });

    test('fecha y hora de recolección (mismas reglas que la base)', () {
      final ahora = DateTime(2030, 1, 10, 10);
      List<String> m(DateTime? f, {DateTime? deseada}) => ValidadorPedido.recoleccion(
              fechaRecoleccion: f, fechaDeseada: deseada, ahora: ahora)
          .where((a) => a.bloquea)
          .map((a) => a.mensaje)
          .toList();
      expect(m(null), ['Elige la fecha y hora de recolección.']);
      expect(m(DateTime(2030, 1, 10, 10, 20)).single, contains('30 minutos'));
      expect(m(DateTime(2030, 1, 10, 12)), isEmpty);
      expect(m(DateTime(2030, 4, 1)).single, contains('60 días'));
      expect(m(DateTime(2030, 1, 12, 9), deseada: DateTime(2030, 1, 11)).single, contains('antes de la recolección'));
      expect(m(DateTime(2030, 1, 12, 9), deseada: DateTime(2030, 1, 12)), isEmpty);
    });

    test('a domicilio se exige dirección y recolección; en sucursal no', () {
      const dir = Direccion(id: 'd', alias: 'Casa', direccion: 'Hidalgo 45', ciudad: 'Dolores', estado: 'Gto', codigoPostal: '37800');
      final hoy = DateTime(2030, 1, 10, 10);
      final domicilio = ValidadorPedido.errores(
          requiereEntrega: true, direccion: dir, fechaDeseada: null, hoy: hoy, lineas: [LineaBorrador(servicio: servicioPrueba, cantidad: 2)]);
      expect(domicilio.map((e) => e.mensaje), contains('Elige la fecha y hora de recolección.'));
      final sucursal = ValidadorPedido.errores(
          requiereEntrega: false, direccion: null, fechaDeseada: null, hoy: hoy, lineas: [LineaBorrador(servicio: servicioPrueba, cantidad: 2)]);
      expect(sucursal, isEmpty);
      final avisos = ValidadorPedido.paso1(
          requiereEntrega: true, direccion: dir, fechaDeseada: null, hoy: hoy, fechaRecoleccion: DateTime(2030, 1, 11, 9));
      expect(avisos.any((a) => a.mensaje.contains('mapa')), isTrue, reason: 'sugiere ubicar la dirección en el mapa');
    });

    test('precio estimado = suma de cantidad × precio de referencia', () {
      expect(precioEstimado([LineaBorrador(servicio: servicioPrueba, cantidad: 4)]), 112);
      expect(
          precioEstimado([
            LineaBorrador(servicio: servicioPrueba, cantidad: 4),
            const LineaBorrador(servicio: Servicio(id: 'x', nombre: 'A la medida', descripcion: '', unidad: 'pieza'), cantidad: 1),
          ]),
          isNull,
          reason: 'si algo se cotiza a la medida no hay estimado completo');
      expect(precioEstimado(const []), isNull);
    });

    test('pedido y dirección con coordenadas', () {
      final p = Pedido.desdeMapa({
        'id': 'p', 'numero_pedido': 7, 'cliente_id': 'c', 'estado': 'en_camino', 'requiere_entrega': true,
        'fecha_creacion': '2030-01-01T10:00:00Z', 'precio_estimado': '112.00', 'total': 120,
        'fecha_recoleccion': '2030-01-02T15:00:00Z', 'latitud_entrega': 21.15, 'longitud_entrega': -100.93,
        'repartidor': {'nombre': 'Raúl', 'apellidos': 'Ruta'}, 'repartidor_id': 'r',
      });
      expect(p.estado.enRuta, isTrue);
      expect(p.precioEstimado, 112);
      expect(p.tieneUbicacionEntrega, isTrue);
      expect(p.repartidorNombre, 'Raúl Ruta');
      expect(p.tieneTotalAprobado, isTrue);
      expect(p.etapas, EstadoPedido.etapasDomicilio);
      final d = Direccion.desdeMapa({
        'id': 'd', 'alias': 'Casa', 'direccion': 'Hidalgo 45', 'colonia': 'Centro', 'ciudad': 'Dolores',
        'estado': 'Gto', 'codigo_postal': '37800', 'latitud': 21.1, 'longitud': -100.9,
      });
      expect(d.lineaCorta, 'Hidalgo 45, Col. Centro');
      expect(d.aMapa()['latitud'], 21.1);
      expect(d.completa, contains('Centro'));
    });

    test('seguimiento: el mapa solo se muestra en ruta', () {
      final enRuta = Seguimiento.desdeMapa({
        'pedido_id': 'p', 'estado': 'en_camino', 'en_ruta': true,
        'ubicacion': {'latitud': 21.15, 'longitud': -100.93, 'fecha': '2030-01-01T10:00:00Z'},
        'repartidor': {'nombre': 'Raúl R', 'telefono': '4181112233'},
      });
      expect(enRuta.mostrarMapa, isTrue);
      expect(enRuta.posicion!.reciente(DateTime.utc(2030, 1, 1, 10, 2)), isTrue);
      expect(enRuta.posicion!.reciente(DateTime.utc(2030, 1, 1, 10, 5)), isFalse);
      final fuera = Seguimiento.desdeMapa({'pedido_id': 'p', 'estado': 'listo', 'en_ruta': false, 'ubicacion': null});
      expect(fuera.mostrarMapa, isFalse);
      expect(fuera.posicion, isNull);
    });

    test('servicios del repartidor y estado operativo', () {
      final s = ServicioRuta.desdeMapa({
        'id': 'p', 'numero_pedido': 9, 'estado': 'listo', 'fase': 'entrega', 'saldo': 50, 'metodo_pago': 'efectivo',
        'servicios': [{'nombre': 'Solo lavado', 'cantidad': 4, 'unidad': 'kg'}], 'cliente_nombre': 'Carla',
      });
      expect(s.fase, FaseServicio.entrega);
      expect(s.porCobrar, isTrue);
      expect(s.resumen, 'Solo lavado (4 kg)');
      final r = ResumenRepartidor.desdeMapa({'id': 'r', 'nombre': 'Rosa', 'disponibilidad': 'no_disponible', 'estado_operativo': 'no_disponible'});
      expect(r.asignable, isFalse);
      expect(r.estadoOperativo, EstadoOperativo.noDisponible);
    });

    test('permisos del repartidor', () {
      expect(NivelRol.repartidor.esPersonal, isFalse);
      expect(NivelRol.repartidor.puede(Permiso.atenderRutas), isTrue);
      expect(NivelRol.repartidor.puede(Permiso.verTodosLosPedidos), isFalse);
      expect(NivelRol.repartidor.puede(Permiso.crearPedido), isFalse);
      expect(NivelRol.empleado.puede(Permiso.asignarRepartidor), isTrue);
      expect(NivelRol.cliente.puede(Permiso.asignarRepartidor), isFalse);
      expect(NivelRol.desde('repartidor'), NivelRol.repartidor);
    });
  });
}
