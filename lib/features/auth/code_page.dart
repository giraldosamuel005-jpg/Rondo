import 'dart:async'; // Timer (cuenta regresiva para reenviar)

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/ingreso/servicio_ingreso.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/rondo_colors.dart';
import '../../core/utils/formato.dart';
import '../../core/widgets/blob_background.dart';
import '../../core/widgets/code_input.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/rondo_back_button.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/vinculos/vinculos.dart';
import '../onboarding/profile_page.dart';
import '../shell/main_shell.dart';

/// 04 · Código (RF-01): sale el SMS y la persona escribe el código.
class CodePage extends StatefulWidget {
  const CodePage({super.key, required this.celular});

  /// Número que escribió en Entrar (10 dígitos, sin +57).
  final String celular;

  @override
  State<CodePage> createState() => _CodePageState();
}

class _CodePageState extends State<CodePage> {
  static const _intentosMaximos = 3;
  static const _segundosParaReenviar = 30;

  late final ServicioIngreso _ingreso = context.read<ServicioIngreso?>() ?? const IngresoSimulado();
  final _codigoController = TextEditingController();
  int _intentosRestantes = _intentosMaximos;
  int _segundosRestantes = 0;
  Timer? _temporizador;

  /// El SMS que salió. `null` mientras se envía o si no se pudo enviar.
  EnvioCodigo? _envio;
  bool _enviando = false;
  bool _confirmando = false;

  // Error actual: título (el problema) y mensaje (la salida).
  String? _errorTitulo;
  String? _errorMensaje;

  @override
  void initState() {
    super.initState();
    // Al abrir la pantalla sale el SMS.
    WidgetsBinding.instance.addPostFrameCallback((_) => _enviar());
  }

  @override
  void dispose() {
    _temporizador?.cancel(); // Si no se cancela, el reloj sigue corriendo
    _codigoController.dispose();
    super.dispose();
  }

  void _iniciarTemporizador() {
    _segundosRestantes = _segundosParaReenviar;
    _temporizador?.cancel();
    _temporizador = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_segundosRestantes == 0) {
        timer.cancel();
        return;
      }
      setState(() => _segundosRestantes--);
    });
  }

  void _mostrarError(ErrorIngreso e) {
    _errorTitulo = e.titulo;
    _errorMensaje = e.mensaje;
  }

  /// Pide el SMS (o lo vuelve a pedir).
  Future<void> _enviar() async {
    if (_enviando) return;
    final anterior = _envio;
    setState(() {
      _enviando = true;
      _codigoController.clear();
      _errorTitulo = null;
      _errorMensaje = null;
    });
    try {
      final envio = await _ingreso.enviarCodigo(widget.celular, anterior: anterior);
      if (!mounted) return;
      setState(() {
        _envio = envio;
        _intentosRestantes = _intentosMaximos;
        _iniciarTemporizador();
      });
      if (anterior != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Te enviamos un código nuevo.')),
        );
      }
      // Si Android lee el SMS solo, se entra sin escribir nada.
      envio.automatico.then((_) {
        if (mounted && identical(_envio, envio)) _entrar();
      }, onError: (Object _) {});
    } on ErrorIngreso catch (e) {
      if (!mounted) return;
      setState(() {
        _mostrarError(e);
        _segundosRestantes = 0; // Puede volver a pedirlo ya
      });
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _confirmar() async {
    final envio = _envio;
    if (envio == null || _confirmando) return;
    setState(() => _confirmando = true);
    try {
      // Si acaba de cerrar sesión, primero termina de cerrarse la anterior:
      // si no, ese cierre sacaría también a esta.
      await context.read<Vinculos?>()?.esperarCierre();
      await _ingreso.confirmar(envio, _codigoController.text);
      if (mounted) _entrar();
    } on ErrorIngreso catch (e) {
      if (!mounted) return;
      setState(() {
        _codigoController.clear(); // Para que vuelva a escribirlo sin borrar
        if (e.motivo != MotivoIngreso.codigoIncorrecto) {
          _mostrarError(e);
          if (e.motivo == MotivoIngreso.expirado) _segundosRestantes = 0;
          return;
        }
        _intentosRestantes--;
        if (_intentosRestantes > 0) {
          final palabra = _intentosRestantes == 1 ? 'intento' : 'intentos';
          _errorTitulo = ErrorIngreso.incorrecto.titulo;
          _errorMensaje = 'Te quedan $_intentosRestantes $palabra. También puedes pedir uno nuevo.';
        } else {
          _errorTitulo = 'Demasiados intentos fallidos.';
          _errorMensaje = 'Pide un código nuevo para continuar.';
        }
      });
    } finally {
      if (mounted) setState(() => _confirmando = false);
    }
  }

  /// El código fue correcto: sigue el registro, o Inicio si ya lo tenía.
  void _entrar() {
    // Reemplaza esta pantalla por el registro: "atrás" vuelve a Entrar,
    // no a escribir el código otra vez.
    final estado = context.read<AppState>();
    estado.iniciarSesion(widget.celular);
    // Quien ya terminó su registro (entra con el código porque no pudo con
    // la huella, RF-02) va directo a Inicio, sin repetir el registro.
    if (estado.registroCompleto) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const MainShell()),
        (_) => false,
      );
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const ProfilePage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.rondo;
    final t = Theme.of(context).textTheme;
    final hayError = _errorTitulo != null;
    final largo = _ingreso.largoCodigo;
    final puedeConfirmar = _envio != null &&
        !_confirmando &&
        _codigoController.text.length == largo &&
        _intentosRestantes > 0;
    final puedeReenviar = !_enviando && !_confirmando && _segundosRestantes == 0;
    final segundos = _segundosRestantes.toString().padLeft(2, '0');

    return Scaffold(
      body: BlobBackground(
        blobs: BlobBackground.codigo,
        child: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverFillRemaining(
                  hasScrollBody: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 8),
                      const Align(alignment: Alignment.centerLeft, child: RondoBackButton()),
                      const SizedBox(height: 22),
                      Text('Escribe el código', style: t.headlineLarge),
                      const SizedBox(height: 8),
                      Text.rich(
                        TextSpan(
                          text: _enviando && _envio == null ? 'Enviándolo al ' : 'Lo enviamos al ',
                          children: [
                            TextSpan(
                              text: formatearCelular(widget.celular),
                              style: TextStyle(fontWeight: FontWeight.w600, color: c.text),
                            ),
                            const TextSpan(text: '.'),
                          ],
                        ),
                        style: t.bodyMedium!.copyWith(fontSize: 16),
                      ),
                      const SizedBox(height: 28),

                      // ---------- Las casillas ----------
                      CodeInput(
                        largo: largo,
                        controller: _codigoController,
                        hasError: hayError,
                        onChanged: (_) => setState(() {
                          // Al volver a escribir se quita el coral, salvo que
                          // ya no queden intentos.
                          if (_intentosRestantes > 0) {
                            _errorTitulo = null;
                            _errorMensaje = null;
                          }
                        }),
                      ),

                      if (hayError) ...[
                        const SizedBox(height: 14),
                        ErrorBanner(title: _errorTitulo!, message: _errorMensaje!),
                      ],

                      const Spacer(),
                      const SizedBox(height: 24),

                      // ---------- Aviso: el SMS llega sin datos ----------
                      Glass(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Icon(Icons.sms_outlined, size: 22, color: c.accent),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Sin datos móviles, el código llega igual por SMS.',
                                style: t.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // ---------- Botones ----------
                      PrimaryButton(
                        label: _confirmando ? 'Confirmando…' : 'Confirmar',
                        onPressed: puedeConfirmar ? _confirmar : null,
                      ),
                      const SizedBox(height: 10),
                      SecondaryButton(
                        label: _enviando
                            ? 'Enviando el código…'
                            : _envio == null
                                ? 'Enviar el código otra vez'
                                : _segundosRestantes == 0
                                    ? 'Reenviar código'
                                    : 'Reenviar en 0:$segundos',
                        onPressed: puedeReenviar ? _enviar : null,
                      ),
                      const SizedBox(height: 12),

                      // Solo en el modo simulado (pruebas, demo sin SMS).
                      if (_ingreso.codigoDePrueba case final codigo?) ...[
                        Text(
                          'Código de prueba: $codigo',
                          textAlign: TextAlign.center,
                          style: t.bodySmall,
                        ),
                        const SizedBox(height: 12),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
