import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rondo/core/theme/rondo_colors.dart';
import 'package:rondo/core/widgets/glass_field.dart';

/// Un campo que muestra su error hasta que la persona empieza a escribir,
/// igual que el nombre del paso 1.
class _Formulario extends StatefulWidget {
  const _Formulario();

  @override
  State<_Formulario> createState() => _FormularioState();
}

class _FormularioState extends State<_Formulario> {
  final controlador = TextEditingController();
  String? error = 'Escribe tu nombre para continuar.';

  @override
  void dispose() {
    controlador.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GlassField(
        label: '¿Cómo te llamas?',
        controller: controlador,
        errorText: error,
        onChanged: (_) {
          if (error != null) setState(() => error = null);
        },
      );
}

void main() {
  testWidgets('al escribir con el error visible, el campo no pierde el foco', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: [RondoColors.light]),
        home: const Scaffold(body: _Formulario()),
      ),
    );
    expect(find.text('Escribe tu nombre para continuar.'), findsOneWidget);

    await tester.tap(find.byType(TextField));
    await tester.pump();
    final campoAntes = tester.state<EditableTextState>(find.byType(EditableText));
    await tester.enterText(find.byType(TextField), 'J');
    await tester.pump();

    // El error se fue y el campo sigue siendo el mismo, activo y conectado al
    // teclado: se puede seguir escribiendo.
    expect(find.text('Escribe tu nombre para continuar.'), findsNothing);
    final campoDespues = tester.state<EditableTextState>(find.byType(EditableText));
    expect(identical(campoAntes, campoDespues), isTrue);
    expect(campoDespues.widget.focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.hasAnyClients, isTrue);
  });
}
