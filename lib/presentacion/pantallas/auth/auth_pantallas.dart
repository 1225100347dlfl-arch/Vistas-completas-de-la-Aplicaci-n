import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/aviso_privacidad.dart';
import '../../../core/errores.dart';
import '../../../core/tema/tema.dart';
import '../../../core/validadores.dart';
import '../../componentes/cambiar_usuario.dart' show CuentasRapidas;
import '../../componentes/componentes.dart';
import '../../proveedores/base.dart';
import '../../proveedores/sesion.dart';
import '../../../core/tema/iconos.dart';

/// Marco común de las pantallas de autenticación: encabezado con degradado y
/// formulario en una tarjeta, centrado en pantallas grandes.
class _MarcoAuth extends StatelessWidget {
  const _MarcoAuth({required this.titulo, required this.subtitulo, required this.child, this.atras = false});
  final String titulo;
  final String subtitulo;
  final Widget child;
  final bool atras;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(children: [
          Container(
            width: double.infinity,
            clipBehavior: Clip.antiAlias,
            decoration: const BoxDecoration(
              gradient: PaletaLava.degradado,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
            ),
            child: Stack(children: [
              // Burbujas decorativas, como en la pantalla de carga.
              for (final (der, arr, t, o) in const [
                (-40.0, -30.0, 170.0, 0.10),
                (90.0, 60.0, 60.0, 0.08),
                (20.0, 150.0, 34.0, 0.12),
              ])
                Positioned(
                  right: der,
                  top: arr,
                  child: ExcludeSemantics(
                    child: Container(
                      width: t,
                      height: t,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: o),
                        border: Border.all(color: Colors.white.withValues(alpha: o + 0.08)),
                      ),
                    ),
                  ),
                ),
              SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 56),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (atras)
                    IconButton(
                      tooltip: 'Volver',
                      onPressed: () => context.canPop() ? context.pop() : context.go('/login'),
                      icon: const Icon(Ic.arrowBack, color: Colors.white),
                    )
                  else
                    const SizedBox(height: 48),
                  const SizedBox(height: 8),
                  Row(children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                      child: const Icon(Ic.localLaundryService, color: PaletaLava.primario),
                    ),
                    const SizedBox(width: 12),
                    const Text('LavaYa',
                        style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                  ]),
                  const SizedBox(height: 22),
                  Text(titulo,
                      style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  Text(subtitulo, style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 15)),
                ]),
              ),
            ),
            ]),
          ),
          Transform.translate(
            offset: const Offset(0, -32),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Centrado(
                anchoMaximo: 520,
                child: AparecerEscalonado(
                  indice: 1,
                  child: Tarjeta(padding: const EdgeInsets.all(22), child: child),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Campo de contraseña con botón para mostrar u ocultar el texto.
class CampoContrasena extends StatefulWidget {
  /// Crea una instancia de [CampoContrasena].
  const CampoContrasena({
    super.key,
    required this.control,
    this.etiqueta = 'Contraseña',
    this.validador,
    this.accion = TextInputAction.done,
    this.alEnviar,
    this.autofill = AutofillHints.password,
  });

  /// Control.
  final TextEditingController control;
  /// Texto que se muestra al usuario.
  final String etiqueta;
  /// Acción que se ejecuta para validador.
  final String? Function(String?)? validador;
  /// Acción.
  final TextInputAction accion;
  /// Se llama al enviar.
  final VoidCallback? alEnviar;
  /// Autofill.
  final String autofill;

  @override
  State<CampoContrasena> createState() => _CampoContrasenaState();
}

class _CampoContrasenaState extends State<CampoContrasena> {
  bool _oculta = true;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.control,
      obscureText: _oculta,
      textInputAction: widget.accion,
      autofillHints: [widget.autofill],
      onFieldSubmitted: (_) => widget.alEnviar?.call(),
      validator: widget.validador,
      decoration: InputDecoration(
        labelText: widget.etiqueta,
        prefixIcon: const Icon(Ic.lockOutline),
        suffixIcon: IconButton(
          tooltip: _oculta ? 'Mostrar contraseña' : 'Ocultar contraseña',
          icon: Icon(_oculta ? Ic.visibility : Ic.visibilityOff),
          onPressed: () => setState(() => _oculta = !_oculta),
        ),
      ),
    );
  }
}

class _MensajeError extends StatelessWidget {
  const _MensajeError(this.texto);
  final String? texto;

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      child: texto == null
          ? const SizedBox(width: double.infinity)
          : Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: context.colores.peligroSuave, borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                Icon(Ic.errorOutline, color: context.colores.peligro),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(texto!,
                      style: TextStyle(color: context.colores.peligro, fontWeight: FontWeight.w600)),
                ),
              ]),
            ),
    );
  }
}

// =====================================================================
// INICIO DE SESIÓN
// =====================================================================
/// Pantalla de inicio de sesión, con accesos rápidos a las cuentas guardadas en el teléfono.
class LoginPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [LoginPantalla].
  const LoginPantalla({super.key});

  @override
  ConsumerState<LoginPantalla> createState() => _LoginPantallaState();
}

class _LoginPantallaState extends ConsumerState<LoginPantalla> {
  final _form = GlobalKey<FormState>();
  final _correo = TextEditingController();
  final _contrasena = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _correo.dispose();
    _contrasena.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    try {
      await ref.read(authRepoProvider).iniciarSesion(correo: _correo.text, contrasena: _contrasena.text);
      // El router redirige solo cuando la sesión cambia.
    } catch (e) {
      if (mounted) setState(() => _error = traducirError(e).mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _MarcoAuth(
      titulo: 'Bienvenido de nuevo',
      subtitulo: 'Inicia sesión para dar seguimiento a tus pedidos.',
      child: Form(
        key: _form,
        child: AutofillGroup(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _MensajeError(_error),
            const CuentasRapidas(),
            TextFormField(
              key: const Key('login_correo'),
              controller: _correo,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              validator: Validadores.correo,
              decoration: const InputDecoration(labelText: 'Correo electrónico', prefixIcon: Icon(Ic.mailOutline)),
            ),
            const SizedBox(height: 14),
            CampoContrasena(
              key: const Key('login_contrasena'),
              control: _contrasena,
              validador: (v) => (v == null || v.isEmpty) ? 'Escribe tu contraseña' : null,
              alEnviar: _entrar,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => context.push('/recuperar'), child: const Text('¿Olvidaste tu contraseña?')),
            ),
            const SizedBox(height: 6),
            BotonAccion(key: const Key('login_entrar'), texto: 'Iniciar sesión', alPresionar: _entrar),
            const SizedBox(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Text('¿No tienes cuenta?'),
              TextButton(onPressed: () => context.push('/registro'), child: const Text('Crear cuenta')),
            ]),
          ]),
        ),
      ),
    );
  }
}

// =====================================================================
// REGISTRO (siempre crea una cuenta de Cliente)
// =====================================================================
/// Pantalla de registro. Siempre crea una cuenta de cliente.
class RegistroPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [RegistroPantalla].
  const RegistroPantalla({super.key});

  @override
  ConsumerState<RegistroPantalla> createState() => _RegistroPantallaState();
}

class _RegistroPantallaState extends ConsumerState<RegistroPantalla> {
  final _form = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _apellidos = TextEditingController();
  final _correo = TextEditingController();
  final _telefono = TextEditingController();
  final _contrasena = TextEditingController();
  final _confirmacion = TextEditingController();
  bool _terminos = false;
  bool _intentoEnviar = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_nombre, _apellidos, _correo, _telefono, _contrasena, _confirmacion]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _registrar() async {
    setState(() {
      _error = null;
      _intentoEnviar = true;
    });
    final valido = _form.currentState!.validate();
    if (!valido || !_terminos) return;
    try {
      final conSesion = await ref.read(authRepoProvider).registrar(
            nombre: _nombre.text,
            apellidos: _apellidos.text,
            correo: _correo.text,
            telefono: _telefono.text,
            contrasena: _contrasena.text,
          );
      if (!mounted) return;
      if (!conSesion) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Ic.markEmailRead, size: 40),
            title: const Text('Revisa tu correo'),
            content: Text('Te enviamos un enlace a ${_correo.text.trim()} para confirmar tu cuenta. '
                'Después podrás iniciar sesión.'),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendido'))],
          ),
        );
        if (mounted) context.go('/login');
      }
    } catch (e) {
      if (mounted) setState(() => _error = traducirError(e).mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _MarcoAuth(
      atras: true,
      titulo: 'Crea tu cuenta',
      subtitulo: 'Pide servicios, recibe cotizaciones y sigue tus entregas.',
      child: Form(
        key: _form,
        child: AutofillGroup(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _MensajeError(_error),
            TextFormField(
              key: const Key('registro_nombre'),
              controller: _nombre,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.givenName],
              validator: Validadores.nombre,
              decoration: const InputDecoration(labelText: 'Nombre', prefixIcon: Icon(Ic.personOutline)),
            ),
            const SizedBox(height: 14),
            TextFormField(
              key: const Key('registro_apellidos'),
              controller: _apellidos,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.familyName],
              validator: Validadores.apellidos,
              decoration: const InputDecoration(labelText: 'Apellidos', prefixIcon: Icon(Ic.badge)),
            ),
            const SizedBox(height: 14),
            TextFormField(
              key: const Key('registro_correo'),
              controller: _correo,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              validator: Validadores.correo,
              decoration: const InputDecoration(labelText: 'Correo electrónico', prefixIcon: Icon(Ic.mailOutline)),
            ),
            const SizedBox(height: 14),
            TextFormField(
              key: const Key('registro_telefono'),
              controller: _telefono,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.telephoneNumber],
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
              validator: Validadores.telefono,
              decoration: const InputDecoration(
                  labelText: 'Teléfono (10 dígitos)', prefixIcon: Icon(Ic.phone)),
            ),
            const SizedBox(height: 14),
            CampoContrasena(
              key: const Key('registro_contrasena'),
              control: _contrasena,
              accion: TextInputAction.next,
              autofill: AutofillHints.newPassword,
              validador: Validadores.contrasena,
            ),
            const SizedBox(height: 14),
            CampoContrasena(
              key: const Key('registro_confirmacion'),
              control: _confirmacion,
              etiqueta: 'Confirmar contraseña',
              autofill: AutofillHints.newPassword,
              validador: (v) => Validadores.confirmar(v, _contrasena.text),
              alEnviar: _registrar,
            ),
            const SizedBox(height: 14),
            Row(key: const Key('registro_aviso_cliente'), crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Ic.infoOutline, size: 18, color: context.colores.neutro),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tu cuenta será de cliente. Las cuentas de repartidor y de administración las crea el administrador de LavaYa.',
                  style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
                ),
              ),
            ]),
            const SizedBox(height: 6),
            CheckboxListTile(
              key: const Key('registro_terminos'),
              value: _terminos,
              onChanged: (v) => setState(() => _terminos = v ?? false),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Wrap(children: [
                const Text('Acepto los '),
                InkWell(
                  onTap: () => mostrarTerminos(context),
                  child: Text('términos y condiciones',
                      style: TextStyle(color: context.esquema.primary, fontWeight: FontWeight.w700)),
                ),
                const Text(' y el aviso de privacidad.'),
              ]),
              subtitle: _intentoEnviar && !_terminos
                  ? Text('Debes aceptar los términos para continuar', style: TextStyle(color: context.colores.peligro))
                  : null,
            ),
            const SizedBox(height: 8),
            BotonAccion(key: const Key('registro_crear'), texto: 'Crear cuenta', alPresionar: _registrar),
            const SizedBox(height: 10),
            Text(
              'Tu contraseña se guarda cifrada por Supabase Auth; nadie puede leerla.',
              textAlign: TextAlign.center,
              style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Abre el aviso de privacidad y los términos de uso (pantalla completa).
void mostrarTerminos(BuildContext context) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AvisoPrivacidadPantalla()));
}

/// Aviso de privacidad: qué datos usa la app, para qué, quién los ve y cómo
/// ejercer tus derechos. El mismo texto está en docs/POLITICA_PRIVACIDAD.md.
class AvisoPrivacidadPantalla extends StatelessWidget {
  /// Crea una instancia de [AvisoPrivacidadPantalla].
  const AvisoPrivacidadPantalla({super.key});

  static const _terminos = [
    'El precio final es el de la cotización que aceptas; antes de aceptarla no hay cargo.',
    'La fecha de entrega estimada depende de la carga de trabajo y se confirma al revisar tu pedido.',
    'Puedes cancelar tu pedido mientras no hayas aceptado la cotización.',
    'Al recibir tu pedido a domicilio, el repartidor toma una foto como evidencia y puede pedirte el código de entrega que ves en la app.',
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    Widget titulo(String t) => Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 8),
          child: Text(t, style: context.textos.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        );
    Widget punto(String t, {String marca = '•'}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 22, child: Text(marca, style: TextStyle(color: context.esquema.primary, fontWeight: FontWeight.w800))),
            Expanded(child: Text(t, style: context.textos.bodyMedium?.copyWith(height: 1.4))),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Privacidad y términos')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          Centrado(
            anchoMaximo: 720,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                IconoDegradado(Ic.verified, color: context.esquema.primary, tamano: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Aviso de privacidad', style: context.textos.titleLarge),
                    Text('Actualizado el $fechaAvisoPrivacidad',
                        style: context.textos.bodySmall?.copyWith(color: c.neutro)),
                  ]),
                ),
              ]),
              for (final (t, parrafos) in seccionesAvisoPrivacidad) ...[
                titulo(t),
                if (parrafos.length == 1)
                  Text(parrafos.first, style: context.textos.bodyMedium?.copyWith(height: 1.4))
                else
                  for (final p in parrafos) punto(p),
              ],
              titulo('Términos de uso'),
              for (final (i, t) in _terminos.indexed) punto(t, marca: '${i + 1}.'),
            ]),
          ),
        ],
      ),
    );
  }
}

// =====================================================================
// RECUPERAR CONTRASEÑA
// =====================================================================
/// Pantalla para pedir el enlace de recuperación de contraseña.
class RecuperarPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [RecuperarPantalla].
  const RecuperarPantalla({super.key});

  @override
  ConsumerState<RecuperarPantalla> createState() => _RecuperarPantallaState();
}

class _RecuperarPantallaState extends ConsumerState<RecuperarPantalla> {
  final _form = GlobalKey<FormState>();
  final _correo = TextEditingController();
  bool _enviado = false;
  String? _error;

  @override
  void dispose() {
    _correo.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    try {
      await ref.read(authRepoProvider).recuperarContrasena(_correo.text);
      if (mounted) setState(() => _enviado = true);
    } catch (e) {
      if (mounted) setState(() => _error = traducirError(e).mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _MarcoAuth(
      atras: true,
      titulo: 'Recupera tu contraseña',
      subtitulo: 'Te enviaremos un enlace para crear una nueva.',
      child: _enviado
          ? Column(children: [
              Icon(Ic.markEmailRead, size: 56, color: context.colores.exito),
              const SizedBox(height: 12),
              Text('Si existe una cuenta con ${_correo.text.trim()}, recibirás un correo con el enlace.',
                  textAlign: TextAlign.center),
              const SizedBox(height: 18),
              BotonAccion(texto: 'Volver a iniciar sesión', alPresionar: () async => context.go('/login')),
            ])
          : Form(
              key: _form,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _MensajeError(_error),
                TextFormField(
                  key: const Key('recuperar_correo'),
                  controller: _correo,
                  keyboardType: TextInputType.emailAddress,
                  validator: Validadores.correo,
                  onFieldSubmitted: (_) => _enviar(),
                  decoration:
                      const InputDecoration(labelText: 'Correo electrónico', prefixIcon: Icon(Ic.mailOutline)),
                ),
                const SizedBox(height: 18),
                BotonAccion(key: const Key('recuperar_enviar'), texto: 'Enviar enlace', alPresionar: _enviar),
              ]),
            ),
    );
  }
}

/// Se abre desde el enlace del correo (deep link io.lavaya.app://reset-password).
class NuevaContrasenaPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [NuevaContrasenaPantalla].
  const NuevaContrasenaPantalla({super.key});

  @override
  ConsumerState<NuevaContrasenaPantalla> createState() => _NuevaContrasenaPantallaState();
}

class _NuevaContrasenaPantallaState extends ConsumerState<NuevaContrasenaPantalla> {
  final _form = GlobalKey<FormState>();
  final _contrasena = TextEditingController();
  final _confirmacion = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _contrasena.dispose();
    _confirmacion.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    try {
      await ref.read(authRepoProvider).cambiarContrasena(_contrasena.text);
      if (!mounted) return;
      mostrarExito(context, 'Contraseña actualizada');
      await ref.read(sesionProvider).terminarRecuperacion();
    } catch (e) {
      if (mounted) setState(() => _error = traducirError(e).mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _MarcoAuth(
      titulo: 'Nueva contraseña',
      subtitulo: 'Elige una contraseña segura que no uses en otros sitios.',
      child: Form(
        key: _form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _MensajeError(_error),
          CampoContrasena(
            control: _contrasena,
            etiqueta: 'Nueva contraseña',
            accion: TextInputAction.next,
            autofill: AutofillHints.newPassword,
            validador: Validadores.contrasena,
          ),
          const SizedBox(height: 14),
          CampoContrasena(
            control: _confirmacion,
            etiqueta: 'Confirmar contraseña',
            autofill: AutofillHints.newPassword,
            validador: (v) => Validadores.confirmar(v, _contrasena.text),
            alEnviar: _guardar,
          ),
          const SizedBox(height: 18),
          BotonAccion(texto: 'Guardar contraseña', alPresionar: _guardar),
        ]),
      ),
    );
  }
}

/// Pantalla que se muestra cuando la cuenta o su rol están desactivados.
class CuentaInactivaPantalla extends ConsumerWidget {
  /// Crea una instancia de [CuentaInactivaPantalla].
  const CuentaInactivaPantalla({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: SafeArea(
        child: VistaVacia(
          icono: Ic.noAccounts,
          titulo: 'Tu cuenta está desactivada',
          mensaje: 'Comunícate con la administración de LavaYa para reactivarla.',
          accion: 'Cerrar sesión',
          alAccion: () => ref.read(sesionProvider).cerrarSesion(),
        ),
      ),
    );
  }
}
