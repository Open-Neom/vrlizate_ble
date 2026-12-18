## 1.0.0

- Initial public VRlizate SDK v1.0 release of `vrlizate_ble`.
- Extracted VR-focused BLE GATT duplex transport (`VrBleHost`, `VrBleControllerConnector`), 21-byte wire codec (`VrBleWireCodec`), mutual HMAC session authentication (`VrBleHostPeer`, `VrBleClientPeer`), QR pairing page (`VrControllerPairingPage`), secure pairing store (`VrControllerPairingStore`), experience controller contracts (`VrControllerContract`), and 5 GHz hybrid BLE/UDP fast-link (`VrHybridBleUdpHostLink`, `VrHybridBleUdpClientLink`).
- Added `VrBleGattPeripheralAdapter` and `MethodChannelVrBleGattPeripheral` for pluggable native GATT server hosting compatible out-of-the-box with `neom_ble`.
- Added live `Leer QR (Joystick)` camera scanner tab inside `VrDevicePairingPage`, automatic GATT connectable re-advertising on client disconnect with retryable transient HCI/GATT drop classification, and controller contracts for `vmudra_sanctuary`, `spatial_photos_3d`, and `mr_portal_room`.
