import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/tema/iconos.dart';
import '../../core/tema/tema.dart';
import '../../core/validadores.dart';
import '../../dominio/entidades/cuenta_guardada.dart';
import '../../dominio/reglas/nivel_rol.dart';
import '../pantallas/auth/auth_pantallas.dart' show CampoContrasena;
import '../proveedores/sesion.dart';
import 'componentes.dart';

/// Color con el que se distingue cada tipo de usuario.
Color colorDeNivel(NivelRol nivel) => switch (nivel) {
      NivelRol.administrador => const Color(0xFF7C4DDB),
      NivelRol.empleado => PaletaLava.secundario,
      NivelRol.repartidor => const Color(0xFFE07A1F),
      NivelRol.cliente => PaletaLava.primario,
    };

/// Ícono que representa cada tipo de usuario.
IconData iconoDeNivel(NivelRol nivel) => switch (nivel) {
      NivelRol.administrador => Ic.adminPanelSettings,
      NivelRol.empleado => Ic.manageAccounts,
      NivelRol.repartidor => Ic.paqueteCheck,
      NivelRol.cliente => Ic.person,
    };

/// Etiqueta de color con el nombre del rol (cliente, repartidor, administrador).
class EtiquetaRol extends StatelessWidget {
  /// Crea una instancia de [EtiquetaRol].
  const EtiquetaRol({super.key, required this.nivel, required this.texto});
  /// Nivel.
  final NivelRol nivel;
  /// Texto.
  final String texto;

  @override
  Widget build(BuildContext context) {
    final color = colorDeNivel(nivel);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(iconoDeNivel(nivel), size: 13, color: color),
        const SizedBox(width: 4),
        Text(texto, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

/// Abre la hoja "Cambiar de usuario".
Future<void> mostrarCambiarUsuario(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _HojaCambiarUsuario(),
  );
}

class _HojaCambiarUsuario extends ConsumerStatefulWidget {
  const _HojaCambiarUsuario();

  @override
  ConsumerState<_HojaCambiarUsuario> createState() => _HojaCambiarUsuarioState();
}

class _HojaCambiarUsuarioState extends ConsumerState<_HojaCambiarUsuario> {
  late Future<List<CuentaGuardada>> _cuentas = ref.read(sesionProvider).cuentasGuardadas();
  String? _cambiando;

  void _recargar() => setState(() => _cuentas = ref.read(sesionProvider).cuentasGuardadas());

  Future<void> _cambiarA(CuentaGuardada c) async {
    final router = GoRouter.of(context);
    final mensajero = ScaffoldMessenger.of(context);
    final navegador = Navigator.of(context);
    setState(() => _cambiando = c.usuarioId);
    try {
      await ref.read(sesionProvider).cambiarDeCuenta(c.usuarioId);
      navegador.pop();
      router.go('/inicio');
      mensajero.showSnackBar(SnackBar(content: Text('Entraste como ${c.rol.toLowerCase()}: ${c.nombre}')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _cambiando = null);
      mostrarError(context, e);
      _recargar();
    }
  }

  Future<void> _agregar() async {
    final agregada = await showDialog<bool>(context: context, builder: (_) => const _DialogoAgregarCuenta());
    if (agregada == true && mounted) {
      Navigator.of(context).pop();
      GoRouter.of(context).go('/inicio');
    }
  }

  @override
  Widget build(BuildContext context) {
    final actual = ref.watch(perfilActualProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: FutureBuilder<List<CuentaGuardada>>(
          future: _cuentas,
          builder: (context, snap) {
            final cuentas = snap.data ?? const <CuentaGuardada>[];
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Cambiar de usuario', style: context.textos.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text('Toca una cuenta para entrar sin escribir la contraseña. Cada cuenta tiene sus propios permisos.',
                  style: context.textos.bodySmall),
              const SizedBox(height: 14),
              if (snap.connectionState != ConnectionState.done)
                const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
              else
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
                  child: ListView(shrinkWrap: true, children: [
                    for (final c in cuentas)
                      _FilaCuenta(
                        cuenta: c,
                        esActual: c.usuarioId == actual?.id,
                        cargando: _cambiando == c.usuarioId,
                        alTocar: _cambiando == null && c.usuarioId != actual?.id ? () => _cambiarA(c) : null,
                        alQuitar: c.usuarioId == actual?.id || _cambiando != null
                            ? null
                            : () async {
                                await ref.read(sesionProvider).olvidarCuenta(c.usuarioId);
                                _recargar();
                              },
                      ),
                  ]),
                ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _cambiando == null ? _agregar : null,
                icon: const Icon(Ic.personAddAlt1),
                label: const Text('Agregar otra cuenta'),
              ),
              const SizedBox(height: 6),
              Text(
                'Las cuentas de repartidor y administrador las crea administración. '
                'Aquí solo se guardan las que ya tienes.',
                textAlign: TextAlign.center,
                style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

class _FilaCuenta extends StatelessWidget {
  const _FilaCuenta({
    required this.cuenta,
    required this.esActual,
    required this.cargando,
    this.alTocar,
    this.alQuitar,
  });
  final CuentaGuardada cuenta;
  final bool esActual;
  final bool cargando;
  final VoidCallback? alTocar;
  final VoidCallback? alQuitar;

  @override
  Widget build(BuildContext context) {
    final color = colorDeNivel(cuenta.nivel);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: esActual ? color.withValues(alpha: 0.08) : Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(children: [
              Avatar(cuenta.iniciales, radio: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(cuenta.nombre.isEmpty ? cuenta.correo : cuenta.nombre,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(cuenta.correo, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.textos.bodySmall),
                  const SizedBox(height: 4),
                  EtiquetaRol(nivel: cuenta.nivel, texto: cuenta.rol),
                ]),
              ),
              if (cargando)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                )
              else if (esActual)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Column(children: [
                    Icon(Ic.checkCircle, color: color),
                    Text('Actual', style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w700)),
                  ]),
                )
              else if (alQuitar != null)
                IconButton(
                  tooltip: 'Quitar de este teléfono',
                  icon: const Icon(Ic.close, size: 18),
                  onPressed: alQuitar,
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _DialogoAgregarCuenta extends ConsumerStatefulWidget {
  const _DialogoAgregarCuenta();

  @override
  ConsumerState<_DialogoAgregarCuenta> createState() => _DialogoAgregarCuentaState();
}

class _DialogoAgregarCuentaState extends ConsumerState<_DialogoAgregarCuenta> {
  final _form = GlobalKey<FormState>();
  final _correo = TextEditingController();
  final _contrasena = TextEditingController();
  bool _enviando = false;

  @override
  void dispose() {
    _correo.dispose();
    _contrasena.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    if (_enviando || !_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    try {
      await ref.read(sesionProvider).agregarCuenta(correo: _correo.text, contrasena: _contrasena.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _enviando = false);
      mostrarError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Agregar otra cuenta'),
      content: Form(
        key: _form,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Tu cuenta actual queda guardada para volver con un toque.'),
          const SizedBox(height: 14),
          TextFormField(
            controller: _correo,
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            validator: Validadores.correo,
            decoration: const InputDecoration(labelText: 'Correo electrónico', prefixIcon: Icon(Ic.mailOutline)),
          ),
          const SizedBox(height: 12),
          CampoContrasena(
            control: _contrasena,
            validador: (v) => (v == null || v.isEmpty) ? 'Escribe la contraseña' : null,
            alEnviar: _entrar,
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: _enviando ? null : () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(
          onPressed: _enviando ? null : _entrar,
          child: _enviando
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Entrar'),
        ),
      ],
    );
  }
}

/// En la pantalla de inicio de sesión: cuentas que siguen guardadas en el
/// teléfono para entrar con un toque.
class CuentasRapidas extends ConsumerStatefulWidget {
  /// Crea una instancia de [CuentasRapidas].
  const CuentasRapidas({super.key});

  @override
  ConsumerState<CuentasRapidas> createState() => _CuentasRapidasState();
}

class _CuentasRapidasState extends ConsumerState<CuentasRapidas> {
  late Future<List<CuentaGuardada>> _cuentas = ref.read(sesionProvider).cuentasGuardadas();
  String? _cambiando;

  Future<void> _entrar(CuentaGuardada c) async {
    setState(() => _cambiando = c.usuarioId);
    try {
      await ref.read(sesionProvider).cambiarDeCuenta(c.usuarioId);
      // El router lleva al inicio del rol en cuanto la sesión queda abierta.
    } catch (e) {
      if (!mounted) return;
      mostrarError(context, e);
      setState(() {
        _cambiando = null;
        _cuentas = ref.read(sesionProvider).cuentasGuardadas();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<CuentaGuardada>>(
      future: _cuentas,
      builder: (context, snap) {
        final cuentas = snap.data ?? const <CuentaGuardada>[];
        if (cuentas.isEmpty) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Cuentas en este teléfono', style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final c in cuentas)
            _FilaCuenta(
              cuenta: c,
              esActual: false,
              cargando: _cambiando == c.usuarioId,
              alTocar: _cambiando == null ? () => _entrar(c) : null,
              alQuitar: _cambiando != null
                  ? null
                  : () async {
                      await ref.read(sesionProvider).olvidarCuenta(c.usuarioId);
                      setState(() => _cuentas = ref.read(sesionProvider).cuentasGuardadas());
                    },
            ),
          const SizedBox(height: 6),
          Row(children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text('o entra con otra cuenta', style: context.textos.bodySmall),
            ),
            const Expanded(child: Divider()),
          ]),
          const SizedBox(height: 14),
        ]);
      },
    );
  }
}
