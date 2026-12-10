import 'package:vrlizate_ble/vrlizate_ble.dart';

/// Minimal example inspecting the canonical VRlizate BLE controller buttons.
Map<String, String> describeWireControls() {
  return {
    for (final button in VrControllerButton.values)
      button.wireKey: button.role,
  };
}

void main() {
  final controls = describeWireControls();
  assert(controls.containsKey('A') && controls.containsKey('B'));
}
