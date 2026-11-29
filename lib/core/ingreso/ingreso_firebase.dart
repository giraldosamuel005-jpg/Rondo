import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'servicio_ingreso.dart';

/// [ServicioIngreso] con el SMS de verdad: Firebase Authentication por
/// número de celular (RF-01).
///
/// Para que funcione, en la consola de Firebase:
/// - Authentication → Método de acceso → Teléfono: habilitado.
/// - El proyecto en el plan Blaze (Firebase ya no envía estos SMS gratis).
/// - Configuración del proyecto → la app de Android → las huellas SHA-1 y
///   SHA-256 de la llave con que se firma el APK.
///
/// La cuenta de Firebase queda atada al número: si la persona cambia de
/// celular y entra con el mismo número, vuelve a ser la misma cuenta.
class IngresoFirebase implements ServicioIngreso {
  IngresoFirebase({FirebaseAuth? auth}) : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;

  /// Si en este tiempo no sale el SMS (ni un error), se da por fallido.
  static const _espera = Duration(seconds: 90);

  @override
  int get largoCodigo => 6; // Firebase siempre envía 6 dígitos

  @override
  String? get codigoDePrueba => null;

  @override
  Future<EnvioCodigo> enviarCodigo(String celular, {EnvioCodigo? anterior}) {
    final listo = Completer<EnvioCodigo>();
    final automatico = Completer<void>();
    // Que un error del ingreso automático no quede "sin atender".
    automatico.future.ignore();

    _auth
        .verifyPhoneNumber(
          phoneNumber: '+57$celular',
          forceResendingToken: anterior?.reenvio,
          timeout: const Duration(seconds: 60),
          codeSent: (id, reenvio) {
            if (!listo.isCompleted) {
              listo.complete(EnvioCodigo(id: id, reenvio: reenvio, automatico: automatico.future));
            }
          },
          // Android leyó el SMS solo (o el número ya estaba verificado en
          // este celular): se entra sin escribir nada.
          verificationCompleted: (credencial) async {
            try {
              await _ingresar(credencial);
              if (!automatico.isCompleted) automatico.complete();
              if (!listo.isCompleted) {
                listo.complete(EnvioCodigo(id: '', automatico: automatico.future));
              }
            } on FirebaseAuthException catch (e) {
              _registrar('ingreso automático', e);
            }
          },
          verificationFailed: (e) {
            _registrar('enviar el código', e);
            if (!listo.isCompleted) listo.completeError(_alEnviar(e));
          },
          codeAutoRetrievalTimeout: (_) {},
        )
        .catchError((Object e) {
          if (!listo.isCompleted) {
            listo.completeError(e is FirebaseAuthException ? _alEnviar(e) : ErrorIngreso.sinSms);
          }
        });

    return listo.future.timeout(_espera, onTimeout: () => throw ErrorIngreso.sinSms);
  }

  @override
  Future<void> confirmar(EnvioCodigo envio, String codigo) async {
    final credencial = PhoneAuthProvider.credential(verificationId: envio.id, smsCode: codigo);
    try {
      await _ingresar(credencial).timeout(const Duration(seconds: 30));
    } on FirebaseAuthException catch (e) {
      _registrar('confirmar el código', e);
      throw _alConfirmar(e);
    } on TimeoutException {
      throw ErrorIngreso.sinConfirmar;
    }
  }

  /// Si ya había una sesión anónima (de antes de que existiera el SMS real)
  /// se le agrega el número: así conserva su ID y no pierde sus cuidadores
  /// ni su ficha. Si ese número ya tenía cuenta, entra a esa.
  Future<void> _ingresar(PhoneAuthCredential credencial) async {
    final actual = _auth.currentUser;
    if (actual != null && actual.isAnonymous) {
      try {
        await actual.linkWithCredential(credencial);
        return;
      } on FirebaseAuthException catch (e) {
        if (e.code != 'credential-already-in-use') rethrow;
        await _auth.signInWithCredential(e.credential ?? credencial);
        return;
      }
    }
    await _auth.signInWithCredential(credencial);
  }

  static ErrorIngreso _alEnviar(FirebaseAuthException e) => switch (e.code) {
        'invalid-phone-number' => ErrorIngreso.celularInvalido,
        'too-many-requests' || 'quota-exceeded' => ErrorIngreso.demasiados,
        'web-context-cancelled' || 'web-context-already-presented' => ErrorIngreso.cancelado,
        'operation-not-allowed' ||
        'billing-not-enabled' ||
        'app-not-authorized' ||
        'missing-client-identifier' ||
        'invalid-app-credential' =>
          ErrorIngreso.noHabilitado,
        _ when (e.message ?? '').toUpperCase().contains('BILLING') => ErrorIngreso.noHabilitado,
        _ => ErrorIngreso.sinSms,
      };

  static ErrorIngreso _alConfirmar(FirebaseAuthException e) => switch (e.code) {
        'invalid-verification-code' => ErrorIngreso.incorrecto,
        'session-expired' || 'invalid-verification-id' || 'code-expired' => ErrorIngreso.expirado,
        'too-many-requests' => ErrorIngreso.demasiados,
        _ => ErrorIngreso.sinConfirmar,
      };

  /// En la consola de `flutter run` / `adb logcat`, para saber qué pasó.
  static void _registrar(String paso, FirebaseAuthException e) =>
      debugPrint('Ingreso por SMS, no se pudo $paso: ${e.code} ${e.message}');
}
