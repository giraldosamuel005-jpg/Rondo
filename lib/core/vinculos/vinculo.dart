import 'dart:math';

import '../alertas/alerta_compartida.dart';
import '../models/persona_a_cargo.dart';
import '../utils/formato.dart';

enum EstadoInvitacion { pendiente, aceptada, revocada }

/// Invitación de una persona a alguien para que la cuide (RF-05).
/// El código es el secreto: quien lo tenga puede aceptarla mientras esté
/// pendiente y no haya vencido.
class Invitacion {
  const Invitacion({
    required this.codigo,
    required this.personaUid,
    required this.personaNombre,
    required this.personaCelular,
    required this.celularInvitado,
    required this.nombreInvitado,
    required this.estado,
    required this.expiraEn,
    this.cuidadorUid,
  });

  /// Cuánto dura una invitación sin aceptar.
  static const vigencia = Duration(hours: 48);

  static const largoCodigo = 6;

  /// Sin 0/O ni 1/I/L, que se confunden al leerlos en un SMS.
  static const _alfabeto = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  final String codigo;
  final String personaUid;
  final String personaNombre;
  final String personaCelular;

  /// El celular del contacto tal como lo guardó la persona (10 dígitos).
  final String celularInvitado;
  final String nombreInvitado;
  final EstadoInvitacion estado;
  final DateTime expiraEn;

  /// Quién la aceptó. `null` mientras esté pendiente.
  final String? cuidadorUid;

  /// "K7M2QX". Usa el generador seguro del sistema.
  static String nuevoCodigo([Random? azar]) {
    final generador = azar ?? Random.secure();
    return String.fromCharCodes([
      for (var i = 0; i < largoCodigo; i++) _alfabeto.codeUnitAt(generador.nextInt(_alfabeto.length)),
    ]);
  }

  /// Lo que escribió la persona: " k7m-2qx " → "K7M2QX".
  static String normalizarCodigo(String texto) => texto.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

  static bool codigoValido(String codigo) =>
      codigo.length == largoCodigo && codigo.split('').every(_alfabeto.contains);

  bool vencida(DateTime ahora) => !ahora.isBefore(expiraEn);

  bool vigente(DateTime ahora) => estado == EstadoInvitacion.pendiente && !vencida(ahora);

  /// El SMS que se abre para enviarla.
  String get mensajeSms =>
      'Hola ${primerNombre(nombreInvitado)}, te invito a cuidarme en Rondó. '
      'Instala la app, crea tu cuenta con "Cuido a alguien" y escribe este código: '
      '$codigo. Vence en ${vigencia.inHours} horas.';

  // ---------- Errores (RF-05 y RF-27) ----------

  static const errorCodigo = 'Escribe el código de 6 letras y números que te llegó por SMS.';
  static const errorNoValida = 'Esta invitación ya no es válida.';
  static const errorVencida = 'La invitación expiró. Pide una nueva.';
  static const errorPropia = 'Esta invitación la creaste tú. Debe usarla tu cuidador en su celular.';
  static const errorYaInvitado = 'Ya invitaste a esta persona.';
  static const errorSms = 'No se pudo enviar la invitación. Verifica el número e intenta de nuevo.';

  /// Por qué no se puede aceptar, o `null` si sí se puede.
  /// La misma regla la aplica el servidor (firestore.rules).
  static String? errorAlAceptar(Invitacion? invitacion, {required String cuidadorUid, required DateTime ahora}) {
    if (invitacion == null || invitacion.estado != EstadoInvitacion.pendiente) return errorNoValida;
    if (invitacion.personaUid == cuidadorUid) return errorPropia;
    if (invitacion.vencida(ahora)) return errorVencida;
    return null;
  }
}

/// Vínculo entre una persona y quien la cuida (RF-27). Solo la persona puede
/// cortarlo; desde ese momento el servidor le niega los datos al cuidador.
class Vinculo {
  const Vinculo({
    required this.personaUid,
    required this.cuidadorUid,
    required this.personaNombre,
    required this.personaCelular,
    required this.cuidadorNombre,
    required this.celularInvitado,
    required this.codigo,
    required this.activo,
  });

  final String personaUid;
  final String cuidadorUid;
  final String personaNombre;
  final String personaCelular;
  final String cuidadorNombre;

  /// Con este celular la persona lo tiene en sus contactos.
  final String celularInvitado;

  /// La invitación con la que se creó.
  final String codigo;
  final bool activo;

  String get id => idPara(personaUid, cuidadorUid);

  static String idPara(String personaUid, String cuidadorUid) => '${personaUid}_$cuidadorUid';
}

/// Lo que la persona comparte con sus cuidadores (RF-26). Solo se publica
/// mientras tenga al menos un vínculo activo.
class EstadoCompartido {
  const EstadoCompartido({
    required this.nombre,
    required this.celular,
    required this.enPausa,
    this.ultimoEstoyBien,
    this.cumplimiento,
    this.comparteUbicacion = false,
    this.ubicacion,
    this.ubicacionEn,
    this.ultimaTomaOmitida,
    this.ultimaSenal,
  });

  /// Si el celular no se reporta en este tiempo, el cuidador ve "Sin señal".
  /// Se reporta cada [Vinculos.cadaSenal] (10 min): son 3 reportes perdidos.
  static const sinSenalTras = Duration(minutes: 35);

  final String nombre;
  final String celular;
  final bool enPausa;
  final DateTime? ultimoEstoyBien;
  final int? cumplimiento;

  /// Autorizó que sus cuidadores vean dónde está.
  final bool comparteUbicacion;

  /// Dónde estaba en [ubicacionEn]. `null` si no comparte, pausó su ronda o
  /// todavía no se ha podido leer.
  final Posicion? ubicacion;
  final DateTime? ubicacionEn;

  /// Cuándo marcó que no tomó un medicamento, por última vez.
  final DateTime? ultimaTomaOmitida;

  /// La última vez que su celular se reportó, con la hora del servidor. Solo
  /// la lee el cuidador: la persona no la publica, la pone el servidor.
  final DateTime? ultimaSenal;

  /// Lleva rato sin reportarse estando su ronda activa. En pausa no cuenta:
  /// con la ronda en pausa el celular deja de vigilar a propósito.
  bool sinSenal(DateTime ahora) {
    final ultima = ultimaSenal;
    return !enPausa && ultima != null && ahora.difference(ultima) > sinSenalTras;
  }

  /// Cómo la ve su cuidador. Sin estado publicado todavía: "Sin datos aún".
  /// Con una alerta sin atender, está en alerta. Su ubicación es la más
  /// reciente entre la que comparte y la de su última alerta.
  static PersonaACargo comoPersona(
    Vinculo vinculo,
    EstadoCompartido? estado, {
    List<AlertaCompartida> alertas = const [],
    String relacion = '',
    DateTime? ahora,
  }) {
    return PersonaACargo(
      id: vinculo.personaUid,
      nombre: estado?.nombre ?? vinculo.personaNombre,
      celular: estado?.celular ?? vinculo.personaCelular,
      relacion: relacion,
      estado: switch (estado) {
        _ when alertas.any((a) => !a.atendida) => EstadoPersona.alerta,
        null => EstadoPersona.sinDatos,
        EstadoCompartido(enPausa: true) => EstadoPersona.enPausa,
        _ when estado.sinSenal(ahora ?? DateTime.now()) => EstadoPersona.sinSenal,
        _ => EstadoPersona.activa,
      },
      ubicacion: _ubicacion(estado, alertas),
      comparteUbicacion: estado?.comparteUbicacion ?? false,
      ultimaTomaOmitida: estado?.ultimaTomaOmitida,
      ultimaSenal: estado?.ultimaSenal,
      ultimoEstoyBien: estado?.ultimoEstoyBien,
      cumplimiento: estado?.cumplimiento,
      alertas: [
        for (final a in alertas)
          AlertaPersona(
            id: a.id,
            fecha: a.fecha,
            atendida: a.atendida,
            estabaBien: a.estabaBien,
            prueba: a.prueba,
          ),
      ],
    );
  }

  static Ubicacion? _ubicacion(EstadoCompartido? estado, List<AlertaCompartida> alertas) {
    final alerta = alertas.where((a) => a.posicion != null).firstOrNull;
    final posicion = estado?.ubicacion, en = estado?.ubicacionEn;
    if (posicion != null && en != null && (alerta == null || !alerta.fecha.isAfter(en))) {
      return Ubicacion(
        latitud: posicion.latitud,
        longitud: posicion.longitud,
        descripcion: 'Ubicación compartida',
        fecha: en,
      );
    }
    if (alerta == null) return null;
    return Ubicacion(
      latitud: alerta.posicion!.latitud,
      longitud: alerta.posicion!.longitud,
      // Si la última alerta salió sin ubicación, esta es de antes: que se note.
      descripcion: alertas.first.posicion == null ? 'Última ubicación conocida' : 'Donde sonó la alerta',
      fecha: alerta.fecha,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is EstadoCompartido &&
      other.nombre == nombre &&
      other.celular == celular &&
      other.enPausa == enPausa &&
      other.ultimoEstoyBien == ultimoEstoyBien &&
      other.cumplimiento == cumplimiento &&
      other.comparteUbicacion == comparteUbicacion &&
      other.ubicacion == ubicacion &&
      other.ubicacionEn == ubicacionEn &&
      other.ultimaTomaOmitida == ultimaTomaOmitida &&
      other.ultimaSenal == ultimaSenal;

  @override
  int get hashCode => Object.hash(
        nombre,
        celular,
        enPausa,
        ultimoEstoyBien,
        cumplimiento,
        comparteUbicacion,
        ubicacion,
        ubicacionEn,
        ultimaTomaOmitida,
        ultimaSenal,
      );
}
