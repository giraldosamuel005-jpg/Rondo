import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rondo/core/ingreso/servicio_ingreso.dart';
import 'package:rondo/core/state/app_state.dart';
import 'package:rondo/core/theme/rondo_colors.dart';
import 'package:rondo/core/widgets/primary_button.dart';
import 'package:rondo/features/auth/code_page.dart';
import 'package:rondo/features/onboarding/profile_page.dart';

/// SMS de mentira: responde lo que le digamos y cuenta los envíos.
class IngresoFalso implements ServicioIngreso {
  int envios = 0;
  final List<String> confirmados = [];

  /// Si no es `null`, enviar falla con esto (una vez).
  ErrorIngreso? errorAlEnviar;

  /// Lo que pasa al confirmar un código que no es [correcto].
  ErrorIngreso errorAlConfirmar = ErrorIngreso.incorrecto;
  String correcto = '482915';

  /// Para simular que Android leyó el SMS solo.
  final automatico = Completer<void>();

  @override
  int get largoCodigo => 6;

  @override
  String? get codigoDePrueba => null;

  @override
  Future<EnvioCodigo> enviarCodigo(String celular, {EnvioCodigo? anterior}) async {
    envios++;
    final error = errorAlEnviar;
    if (error != null) {
      errorAlEnviar = null;
      throw error;
    }
    return EnvioCodigo(id: 'envio$envios', automatico: automatico.future);
  }

  @override
  Future<void> confirmar(EnvioCodigo envio, String codigo) async {
    confirmados.add(codigo);
    if (codigo != correcto) throw errorAlConfirmar;
  }
}

void main() {
  late AppState estado;
  late IngresoFalso sms;

  setUp(() {
    estado = AppState();
    sms = IngresoFalso();
  });

  Future<void> abrir(WidgetTester tester, {ServicioIngreso? ingreso}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: estado),
          if (ingreso != null) Provider<ServicioIngreso>.value(value: ingreso),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: [RondoColors.light]),
          home: const CodePage(celular: '3104567891'),
        ),
      ),
    );
    await tester.pump(); // Sale el SMS
    await tester.pump();
  }

  Future<void> escribir(WidgetTester tester, String codigo) async {
    await tester.enterText(find.byType(TextField), codigo);
    await tester.pump();
  }

  Future<void> confirmar(WidgetTester tester) async {
    await tester.tap(find.text('Confirmar'));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('al abrir sale el SMS, y con el código correcto sigue el registro', (tester) async {
    await abrir(tester, ingreso: sms);
    expect(sms.envios, 1);
    expect(find.textContaining('Código de prueba'), findsNothing);

    await escribir(tester, '48291'); // Le falta un dígito
    expect(tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed, isNull);

    await escribir(tester, '482915');
    await confirmar(tester);
    await tester.pumpAndSettle();

    expect(sms.confirmados, ['482915']);
    expect(estado.celular, '3104567891');
    expect(find.byType(ProfilePage), findsOneWidget);
  });

  testWidgets('código incorrecto: dice cuántos intentos quedan y al tercero hay que pedir otro', (tester) async {
    await abrir(tester, ingreso: sms);

    await escribir(tester, '111111');
    await confirmar(tester);
    expect(find.text('El código es incorrecto. Intenta de nuevo.'), findsOneWidget);
    expect(find.textContaining('Te quedan 2 intentos'), findsOneWidget);

    await escribir(tester, '222222');
    await confirmar(tester);
    expect(find.textContaining('Te quedan 1 intento.'), findsOneWidget);

    await escribir(tester, '333333');
    await confirmar(tester);
    expect(find.text('Demasiados intentos fallidos.'), findsOneWidget);
    await escribir(tester, '482915');
    expect(tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed, isNull);
    expect(estado.celular, isNull);
  });

  testWidgets('si el SMS no sale lo dice, y se puede pedir otra vez enseguida', (tester) async {
    sms.errorAlEnviar = ErrorIngreso.sinSms;
    await abrir(tester, ingreso: sms);

    expect(find.text('No pudimos enviar el SMS.'), findsOneWidget);
    expect(find.text('Revisa tu conexión e intenta otra vez.'), findsOneWidget);

    await tester.tap(find.text('Enviar el código otra vez'));
    await tester.pump();
    await tester.pump();
    expect(sms.envios, 2);
    expect(find.text('No pudimos enviar el SMS.'), findsNothing);
    expect(find.text('Reenviar en 0:30'), findsOneWidget);
  });

  testWidgets('si el código venció, lo dice y deja pedir uno nuevo', (tester) async {
    sms.errorAlConfirmar = ErrorIngreso.expirado;
    await abrir(tester, ingreso: sms);

    await escribir(tester, '000000');
    await confirmar(tester);
    expect(find.text('El código expiró.'), findsOneWidget);
    expect(find.text('Reenviar código'), findsOneWidget); // Sin esperar los 30 s
    await tester.tap(find.text('Reenviar código'));
    await tester.pump();
    await tester.pump();
    expect(sms.envios, 2);
    expect(find.text('Te enviamos un código nuevo.'), findsOneWidget);
  });

  testWidgets('si Android lee el SMS solo, entra sin escribir nada', (tester) async {
    sms = IngresoFalso(); // Dentro del reloj de la prueba, para que su aviso llegue a tiempo
    await abrir(tester, ingreso: sms);
    sms.automatico.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(sms.confirmados, isEmpty);
    expect(find.byType(ProfilePage), findsOneWidget);
  });

  testWidgets('sin SMS real (pruebas, demo) el código es 1234 y lo dice', (tester) async {
    await abrir(tester); // Sin servicio: el simulado
    expect(find.text('Código de prueba: 1234'), findsOneWidget);

    await escribir(tester, '1234');
    await confirmar(tester);
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
  });
}
