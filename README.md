# vrlizate_ble

![Arquitectura de vrlizate_ble](doc/overview.png)

Enlace dúplex **Bluetooth Low Energy (BLE GATT)** con autenticación mutua **HMAC-SHA256**, emparejamiento por código QR y promoción automática a **UDP rápido sobre Wi-Fi 5 GHz** (`VrHybridBleUdpHostLink` / `VrHybridBleUdpClientLink`) para el **VRlizate SDK** (`v1.0.0`).

> Versión actual: **1.0.0**. Consulta [CHANGELOG.md](CHANGELOG.md). Permite conectar un segundo smartphone como mando VR sin requerir Internet ni servidor externo.

---

## ¿Qué resuelve y cuándo usarlo?

- **Emparejamiento sin cables y sin latencia perceptible:** empaqueta ejes duales, gatillos, pedales, modo y botones en un frame binario exacto de **21 bytes** (`VrBleWireCodec`) que cabe en un único paquete BLE ATT.
- **Seguridad criptográfica mutua (`VrBleHostPeer` / `VrBleClientPeer`):** desafío/respuesta HMAC-SHA256 que impide que dispositivos Bluetooth cercanos suplanten el mando o inyecten entradas.
- **Promoción automática a 5 GHz LAN UDP:** si ambos teléfonos comparten red local, el enlace autenticado sube a UDP firmado (`VRU1`) con micro-retransmisión de pulsaciones discretas y retorno automático a BLE si cae el Wi-Fi.
- **Telemetría rápida de manos (`fastTelemetryV1`):** mientras UDP está activo permite enviar landmarks de manos cada ~65 ms (vs. 420 ms por BLE puro), con watchdog de frescura de 700 ms.
- **Contratos declarativos de botones (`VrDemoControls`):** una sola tabla describe qué hace cada tecla en tu experiencia para rotular tanto el teléfono mando como el HUD del visor.

---

## Instalación

```yaml
dependencies:
  vrlizate_ble: ^1.0.0
  vrlizate_joystick: ^1.0.0
```

---

## Ejemplos de implementación

Consulta los 3 escenarios verificables en [example/vrlizate_ble_example.dart](example/vrlizate_ble_example.dart).

### 1. Codificar y decodificar un estado de mando en 21 bytes binarios

```dart
import 'dart:convert';
import 'package:vrlizate_ble/vrlizate_ble.dart';

final raw = jsonEncode({
  'sequence': 42,
  'mode': 'joystick',
  'stickX': 0.75,
  'stickY': -0.50,
  'lookX': 0.0, 'lookY': 0.0, 'laserX': 0.0, 'laserY': 0.0,
  'steering': 0.0, 'throttle': 0.0, 'brake': 0.0,
  'btnA': true, 'btnR': true, 'controllerVisible': true,
});

final bytes = VrBleWireCodec.encode(raw, allowPointerPosture: true);
assert(bytes.length == 21);
final restored = VrBleWireCodec.decode(bytes, allowPointerPosture: true);
```

### 2. Declarar el contrato de botones de una experiencia VR

```dart
const controls = VrDemoControls(
  'vr_space_shooter',
  {
    VrControllerButton.a: 'Confirmar menú',
    VrControllerButton.b: 'Salir al lobby',
    VrControllerButton.r: 'Disparar láser',
    VrControllerButton.l: 'Escudo de pulso',
  },
  mode: RemoteControllerMode.joystick,
);
final hudLabels = controls.wireLabels; // {'A': 'Confirmar menú', ...}
```

### 3. Inyectar un backend nativo GATT periférico en el visor (`VrBleHost`)

```dart
// El visor requiere un backend GATT (p. ej. neom_ble en dev.neom.ble/gatt_server
// o tu propia implementación de VrBleGattPeripheralAdapter):
try {
  final host = VrBleHost(gatt: myNativeGattAdapter);
  await host.start();
} on VrBlePeripheralUnsupportedException catch (e) {
  // e.isBackendMissing == true  -> faltó enlazar el plugin nativo GATT
  // e.isBackendMissing == false -> el hardware/SO no soporta modo periférico
  debugPrint(e.message);
}
```

---

## Contrato de plataforma e integración en apps host

`vrlizate_ble` no incluye carpetas nativas `android/` o `ios/` propias; cada capa declara exactamente qué requiere:

| Capa / Rol | Puntos de entrada | Requisitos de runtime | Comportamiento en host standalone |
| --- | --- | --- | --- |
| **Wire y Auth Mutua** | `VrBleWireCodec`, `VrBlePacketLink`, `VrBleHostPeer`, `VrBleClientPeer`, `VrControllerContract` | Pure Dart (`crypto` HMAC-SHA256) | Corre en cualquier isolate Dart/Flutter sin canales nativos. |
| **Upgrade UDP 5 GHz** | `VrHybridBleUdpHostLink`, `VrHybridBleUdpClientLink` | `dart:io` (`RawDatagramSocket`) | Soportado en Android, iOS, macOS, Windows y Linux (**no** Flutter Web). |
| **Persistencia de enlace** | `VrControllerPairingStore`, `VrVisorBleIdentityStore` | `flutter_secure_storage`, `shared_preferences` | Usa las implementaciones estándar de Pub. |
| **Rol Mando (Central)** | `prepareVrBleController`, `VrBleControllerConnector`, `VrBleControllerPage` | Android / iOS + `flutter_blue_plus`, `permission_handler`, `mobile_scanner` | Funciona tras otorgar permisos Bluetooth del SO; lanza `StateError` en escritorio. |
| **Rol Visor (Periférico GATT)** | `VrBleHost`, `VrDevicePairingPage`, `VrBleGattPeripheralAdapter` | Plugin nativo GATT (`dev.neom.ble/gatt_server`) o fábrica propia | Falla rápido con `VrBlePeripheralUnsupportedException` antes de pedir permisos. |
| **Capacidad de radio (opcional)** | `VrBlePeerCapabilities` (`vrlizate/device_capabilities`) | `MethodChannel` opcional en Android | Degrada a `null` tras 900 ms sin bloquear BLE ni UDP. |

> **Compatibilidad `pointerPostureV1`:** capacidad booleana opt-in negociada en el handshake; mantiene exactos los tamaños de paquete `21 / 25 / 43` bytes y rechaza bits no negociados.

---

## Verificación

```sh
flutter analyze
flutter test
```

## Licencia

Apache License 2.0 — consulta [LICENSE](LICENSE).
