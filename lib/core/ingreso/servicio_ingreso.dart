import 'dart:async';

/// RF-01: entrar con el código que llega por SMS al celular.
///
/// Hay dos formas:
/// - [IngresoSimulado]: no envía nada y el código siempre es 1234. Es la que
///   usa la app hoy, porque el proyecto de Firebase no tiene el plan Blaze.
/// - [IngresoFirebase] (en `ingreso_firebase.dart`): el SMS de verdad, con
///   Firebase Authentication. Se enciende compilando con
///   `--dart-define=INGRESO_SMS=true` y necesita el plan Blaze.
abstract class ServicioIngreso {
  /// Cuántos dígitos tiene el código.
  int get largoCodigo;

  /// Solo en el modo simulado: el código que siempre sirve. Con SMS real, `null`.
  String? get codigoDePrueba;

  /// Pide el SMS. Con [anterior], es un reenvío del mismo ingreso.
  /// Lanza [ErrorIngreso] si no se pudo enviar.
  Future<EnvioCodigo> enviarCodigo(String celular, {EnvioCodigo? anterior});

  /// Comprueba el código y deja la sesión iniciada en el servidor.
  /// Lanza [ErrorIngreso] si está mal, venció o no hay conexión.
  Future<void> confirmar(EnvioCodigo envio, String codigo);
}

/// Un SMS que ya salió.
class EnvioCodigo {
  EnvioCodigo({required this.id, this.reenvio, Future<void>? automatico})
      : automatico = automatico ?? Completer<void>().future;

  /// Con qué se comprueba el código en el servidor.
  final String id;

  /// Para reenviar sin empezar de cero (lo pide Firebase).
  final int? reenvio;

  /// Se completa si Android leyó el SMS solo y ya entró: no hace falta que
  /// la persona escriba el código.
  final Future<void> automatico;
}

enum MotivoIngreso { codigoIncorrecto, expirado, otro }

/// Lo que salió mal, ya con los textos de RF-01 para mostrar.
class ErrorIngreso implements Exception {
  const ErrorIngreso(this.titulo, this.mensaje, {this.motivo = MotivoIngreso.otro});

  final String titulo;
  final String mensaje;
  final MotivoIngreso motivo;

  static const incorrecto = ErrorIngreso(
    'El código es incorrecto. Intenta de nuevo.',
    '',
    motivo: MotivoIngreso.codigoIncorrecto,
  );
  static const expirado = ErrorIngreso('El código expiró.', 'Solicita uno nuevo.', motivo: MotivoIngreso.expirado);
  static const sinSms = ErrorIngreso('No pudimos enviar el SMS.', 'Revisa tu conexión e intenta otra vez.');
  static const celularInvalido = ErrorIngreso(
    'Ingresa un número de celular válido.',
    'Vuelve atrás y revisa el número.',
  );
  static const demasiados = ErrorIngreso(
    'Hiciste muchos intentos seguidos.',
    'Espera unos minutos y vuelve a pedir el código.',
  );
  static const noHabilitado = ErrorIngreso(
    'No pudimos enviar el SMS.',
    'El ingreso por SMS no está activado en el servidor de Rondó. Intenta más tarde.',
  );
  static const cancelado = ErrorIngreso(
    'No pudimos enviar el SMS.',
    'Se cerró la verificación antes de terminar. Intenta otra vez.',
  );
  static const sinConfirmar = ErrorIngreso(
    'No pudimos confirmar el código.',
    'Revisa tu conexión e intenta otra vez.',
  );

  @override
  String toString() => '$titulo $mensaje';
}

/// Sin SMS: el código siempre es 1234.
class IngresoSimulado implements ServicioIngreso {
  const IngresoSimulado();

  @override
  int get largoCodigo => 4;

  @override
  String? get codigoDePrueba => '1234';

  @override
  Future<EnvioCodigo> enviarCodigo(String celular, {EnvioCodigo? anterior}) async =>
      EnvioCodigo(id: 'simulado');

  @override
  Future<void> confirmar(EnvioCodigo envio, String codigo) async {
    if (codigo != codigoDePrueba) throw ErrorIngreso.incorrecto;
  }
}
