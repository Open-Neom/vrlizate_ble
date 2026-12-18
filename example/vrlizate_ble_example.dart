import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:vrlizate_ble/vrlizate_ble.dart';
import 'package:vrlizate_joystick/vrlizate_joystick.dart';

/// Escenario 1: Codificación y decodificación binaria compacta de 21 bytes
/// (`VrBleWireCodec`) para transmitir controles por Bluetooth LE sin saturar MTU.
void scenarioCompact21ByteWireRoundTrip() {
  final stateJson = jsonEncode({
    'sequence': 42,
    'mode': 'joystick',
    'stickX': 0.75,
    'stickY': -0.50,
    'lookX': 0.0,
    'lookY': 0.0,
    'laserX': 0.0,
    'laserY': 0.0,
    'steering': 0.0,
    'throttle': 0.0,
    'brake': 0.0,
    'btnA': true,
    'btnR': true,
    'controllerVisible': true,
    'pointerPoseReady': true,
  });

  final binary = VrBleWireCodec.encode(
    stateJson,
    allowPointerPosture: true,
    allowShoulderButtons: true,
  );
  assert(binary.length == VrBleWireCodec.statePacketBytes); // Exactamente 21 bytes

  final decodedJson = VrBleWireCodec.decode(
    binary,
    allowPointerPosture: true,
    allowShoulderButtons: true,
  );
  final decoded = jsonDecode(decodedJson) as Map<String, Object?>;
  assert(decoded['sequence'] == 42 && decoded['btnA'] == true);
  debugPrint(
    '[1] Paquete BLE binario: ${binary.length} B | '
    'seq=${decoded['sequence']}, btnA=${decoded['btnA']}, stickX=${decoded['stickX']}',
  );
}

/// Escenario 2: Definir un contrato declarativo de botones por experiencia (`VrDemoControls`).
/// El mismo contrato rotula el mando físico/virtual y el HUD dentro del visor.
void scenarioExperienceButtonContract() {
  const spaceShooterControls = VrDemoControls(
    'vr_space_shooter',
    {
      VrControllerButton.a: 'Confirmar menú',
      VrControllerButton.b: 'Salir al lobby',
      VrControllerButton.r: 'Disparar láser',
      VrControllerButton.l: 'Escudo de pulso',
      VrControllerButton.x: 'Cambiar arma',
    },
    mode: RemoteControllerMode.joystick,
  );

  assert(spaceShooterControls.binds(VrControllerButton.r));
  assert(spaceShooterControls.label(VrControllerButton.r) == 'Disparar láser');
  debugPrint(
    '[2] Contrato "${spaceShooterControls.demoId}": '
    '${spaceShooterControls.wireLabels}',
  );
}

/// Escenario 3: Inspeccionar todos los botones canónicos del protocolo BLE.
void scenarioCanonicalButtonMap() {
  final roles = {
    for (final b in VrControllerButton.values) b.wireKey: b.role,
  };
  assert(roles.containsKey('A') && roles.containsKey('ZL') && roles.containsKey('ZR'));
  debugPrint('[3] Botones canónicos BLE (${roles.length}): ${roles.keys.join(', ')}');
}

void main() {
  scenarioCompact21ByteWireRoundTrip();
  scenarioExperienceButtonContract();
  scenarioCanonicalButtonMap();
}
