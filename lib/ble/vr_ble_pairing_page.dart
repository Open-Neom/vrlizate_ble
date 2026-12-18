import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sint/sint.dart';
import 'package:vrlizate/vrlizate.dart';
import 'package:vrlizate_joystick/vrlizate_joystick.dart';

import '../gatt/vr_ble_gatt_peripheral.dart';
import 'vr_ble_transport.dart';
import 'vr_controller_pairing_store.dart';

Widget buildVrPairedController(
  BuildContext context,
  VrPairingPayload payload, {
  VrControllerPairingStore? pairingStore,
}) {
  final store = pairingStore ?? VrControllerPairingStore.instance;
  if (payload.transportType != VrTransportType.bluetoothLe) {
    return const VrControllerPairingPage(
      supportedTransports: {VrTransportType.bluetoothLe},
      controllerBuilder: buildVrPairedController,
    );
  }
  bool matchesOriginal(VrControllerConnectionTarget? target) {
    // BLE links report no socket target. A foreign destination cannot save or
    // invalidate this authenticated invitation.
    return target == null;
  }

  void remember(VrControllerConnectionTarget? target) {
    if (matchesOriginal(target)) unawaited(store.remember(payload));
  }

  void expired(VrControllerConnectionTarget? target) {
    if (matchesOriginal(target)) unawaited(store.forget(matching: payload));
  }

  return VrBleControllerPage(
    payload: payload,
    onConnected: remember,
    onSessionExpired: expired,
  );
}

class VrBleControllerPage extends StatefulWidget {
  const VrBleControllerPage({
    super.key,
    required this.payload,
    this.connector,
    this.prepareBluetooth,
    this.onConnected,
    this.onSessionExpired,
  });
  final VrPairingPayload payload;
  final VrBleControllerConnector? connector;
  final Future<void> Function()? prepareBluetooth;
  final ValueChanged<VrControllerConnectionTarget?>? onConnected;
  final ValueChanged<VrControllerConnectionTarget?>? onSessionExpired;
  @override
  State<VrBleControllerPage> createState() => _BleControllerPageState();
}

class _BleControllerPageState extends State<VrBleControllerPage>
    with WidgetsBindingObserver {
  late final _connector = widget.connector ?? VrBleControllerConnector();
  // Preserve callback identity across background/resume rebuilds.
  late final Future<VrControllerLink> Function() _connect = _connectToViewer;
  Future<VrControllerLink> _connectToViewer() =>
      _connector.connect(widget.payload);
  bool _prepared = false;
  bool _preparing = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepare());
  }

  Future<void> _prepare() async {
    if (!mounted || _preparing) return;
    setState(() {
      _preparing = true;
      _error = null;
    });
    try {
      await (widget.prepareBluetooth ?? prepareVrBleController)();
      if (mounted) setState(() => _prepared = true);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Activa Bluetooth y permite Dispositivos cercanos. '
              'En Android 11 o anterior, permite y activa también Ubicación para buscar el visor.',
        );
      }
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Do not cancel on inactive: an Android permission dialog is inactive too.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _connector.cancel();
    }
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connector.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !_prepared
      ? Scaffold(
          backgroundColor: const Color(0xFF080E1D),
          appBar: AppBar(
            backgroundColor: const Color(0xFF0D162C),
            title: const Text('Conectar mando Bluetooth'),
          ),
          body: Center(
            child: _error == null
                ? Container(
                    constraints: const BoxConstraints(maxWidth: 360),
                    margin: const EdgeInsets.all(24),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 28,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF101933),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.cyanAccent.withValues(alpha: 0.45),
                      ),
                    ),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(color: Colors.cyanAccent),
                        SizedBox(height: 18),
                        Text(
                          'Sincronizando Joystick con el Visor VR…',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Preparando canal Bluetooth LE y abriendo controles del Home 3D…',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!),
                      ),
                      FilledButton(
                        onPressed: _prepare,
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
          ),
        )
      : PhoneControllerPage(
          allowWifiConnection: false,
          sessionToken: widget.payload.sessionToken,
          transportType: VrTransportType.bluetoothLe,
          autoConnect: true,
          isChildRole: true,
          connectionTimeout: const Duration(seconds: 40),
          connectionLabel: 'Bluetooth LE · Visor',
          linkConnector: _connect,
          onConnected: widget.onConnected,
          onSessionExpired: widget.onSessionExpired,
        );
}

/// A single pre-headset setup route. An authenticated link completes this route
/// alone and leaves Home/service alive. Pairing uses Bluetooth exclusively and
/// lets the user switch between showing this Visor's QR or scanning a Visor's
/// QR with the camera when this smartphone acts as the Joystick.
class VrDevicePairingPage extends StatefulWidget {
  const VrDevicePairingPage({
    super.key,
    required this.service,
    required this.startBluetooth,
    required this.onCompleted,
    this.autoStart = false,
    this.initialScanTab = false,
    this.hasRegisteredPeer = false,
    this.syncingPeerListenable,
    this.cameraFactory,
    this.customInviteBuilder,
    this.scanHeaderBannerBuilder,
    this.scanSupportedTransports = const {VrTransportType.bluetoothLe},
    this.scanControllerBuilder,
  });

  final VrRemoteControllerService service;
  final Future<VrPairingPayload> Function() startBluetooth;
  final ValueChanged<bool> onCompleted;
  final bool autoStart;

  /// When `true`, opens directly on the **Leer QR (Joystick)** camera scanner
  /// tab instead of the **Mostrar QR (Visor)** tab.
  final bool initialScanTab;

  final bool hasRegisteredPeer;
  final ValueListenable<bool>? syncingPeerListenable;

  /// Optional camera backend override forwarded to the embedded QR scanner tab
  /// (useful for desktop/headless widget tests).
  final VrPairingCameraSession Function()? cameraFactory;

  /// Optional custom invite handler (e.g. `vrlizate://beacon?...`) forwarded to
  /// the embedded QR scanner tab.
  final Widget? Function(BuildContext, String rawCode)? customInviteBuilder;

  /// Optional banner displayed above the scanner form inside the QR tab.
  final Widget Function(
    BuildContext context,
    Future<void> Function(Widget page) openCustomPage,
  )?
  scanHeaderBannerBuilder;

  /// Transports accepted by the **Leer QR (Joystick)** tab.
  final Set<VrTransportType> scanSupportedTransports;

  /// Controller route builder invoked after a valid QR scan. Defaults to
  /// [buildVrPairedController].
  final Widget Function(BuildContext, VrPairingPayload)? scanControllerBuilder;

  static Future<bool> show(
    BuildContext context, {
    required VrRemoteControllerService service,
    required VrBleHost bluetooth,
    bool autoStart = true,
    bool initialScanTab = false,
    VrPairingCameraSession Function()? cameraFactory,
    Widget? Function(BuildContext, String rawCode)? customInviteBuilder,
    Widget Function(
      BuildContext context,
      Future<void> Function(Widget page) openCustomPage,
    )?
    scanHeaderBannerBuilder,
  }) {
    final navigator = Sint.resolveNavigator();
    if (navigator == null) return Future<bool>.value(false);
    unawaited(
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]),
    );
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    late final MaterialPageRoute<bool> route;
    var finished = false;
    void complete(bool connected) {
      if (connected) {
        unawaited(VrVisorBleIdentityStore.instance.markPeerRegistered());
      }
      if (finished || !navigator.mounted || !route.isActive) return;
      finished = true;
      if (route.isCurrent) {
        navigator.pop(connected);
      } else {
        navigator.removeRoute(route, connected);
      }
    }

    route = MaterialPageRoute<bool>(
      builder: (_) => VrDevicePairingPage(
        service: service,
        startBluetooth: bluetooth.start,
        onCompleted: complete,
        autoStart: autoStart,
        initialScanTab: initialScanTab,
        hasRegisteredPeer: VrVisorBleIdentityStore.instance.hasRegisteredPeer,
        syncingPeerListenable: bluetooth.syncingPeerListenable,
        cameraFactory: cameraFactory,
        customInviteBuilder: customInviteBuilder,
        scanHeaderBannerBuilder: scanHeaderBannerBuilder,
      ),
    );
    return navigator
        .push(route)
        .then((value) {
          finished = true;
          return value ?? false;
        })
        .whenComplete(() {
          if (navigator.mounted) {
            unawaited(
              SystemChrome.setPreferredOrientations([
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]),
            );
            unawaited(
              SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
            );
          }
        });
  }

  @override
  State<VrDevicePairingPage> createState() => _VrDevicePairingPageState();
}

class _VrDevicePairingPageState extends State<VrDevicePairingPage> {
  StreamSubscription<bool>? _connection;
  bool _busy = false;
  bool _completed = false;
  bool _isPeerSyncing = false;
  bool _showQrWhenRegistered = false;
  late bool _scanQrTab = widget.initialScanTab;
  VrPairingPayload? _invitation;
  String? _error;

  @override
  void initState() {
    super.initState();
    _isPeerSyncing = widget.syncingPeerListenable?.value ?? false;
    widget.syncingPeerListenable?.addListener(_onSyncingPeerChanged);
    _connection = widget.service.onConnectionChanged.listen(
      (_) => _checkConnected(),
    );
    _checkConnected();
    if (widget.autoStart && !_scanQrTab && !widget.service.isConnected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !_completed &&
            !_scanQrTab &&
            _invitation == null &&
            !_busy) {
          unawaited(_start());
        }
      });
    }
  }

  void _selectTab({required bool scanQr}) {
    if (_scanQrTab == scanQr) return;
    setState(() => _scanQrTab = scanQr);
    if (!scanQr &&
        widget.autoStart &&
        !_completed &&
        !widget.service.isConnected &&
        _invitation == null &&
        !_busy) {
      unawaited(_start());
    }
  }

  @override
  void didUpdateWidget(covariant VrDevicePairingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(
      oldWidget.syncingPeerListenable,
      widget.syncingPeerListenable,
    )) {
      oldWidget.syncingPeerListenable?.removeListener(_onSyncingPeerChanged);
      _isPeerSyncing = widget.syncingPeerListenable?.value ?? false;
      widget.syncingPeerListenable?.addListener(_onSyncingPeerChanged);
    }
  }

  void _onSyncingPeerChanged() {
    if (!mounted) return;
    final syncing = widget.syncingPeerListenable?.value ?? false;
    if (_isPeerSyncing != syncing) {
      setState(() => _isPeerSyncing = syncing);
    }
  }

  void _checkConnected() {
    if (!widget.service.isConnected || _completed) return;
    if (mounted) {
      setState(() {});
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _completed || !widget.service.isConnected) return;
      _completed = true;
      widget.onCompleted(true);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final invitation = await widget.startBluetooth();
      parseVrControllerPairingCode(
        invitation.toUri().toString(),
        supportedTransports: const {VrTransportType.bluetoothLe},
      );
      if (mounted) setState(() => _invitation = invitation);
    } on VrBlePeripheralUnsupportedException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'No se pudo iniciar Bluetooth. Actívalo y permite Dispositivos cercanos '
              'en Ajustes y vuelve a intentarlo.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    widget.syncingPeerListenable?.removeListener(_onSyncingPeerChanged);
    _connection?.cancel();
    super.dispose();
  }

  Widget _buildSyncLoadingCard({
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? actionButton,
  }) {
    return Container(
      key: const ValueKey('ble-sync-loading-card'),
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      decoration: BoxDecoration(
        color: const Color(0xFF101933),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.cyanAccent.withValues(alpha: 0.55),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.cyanAccent.withValues(alpha: 0.14),
            blurRadius: 18,
            spreadRadius: 2,
          ),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.cyanAccent, size: 32),
            const SizedBox(height: 12),
            const CircularProgressIndicator(color: Colors.cyanAccent),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12.5,
                height: 1.32,
              ),
            ),
            if (actionButton != null) ...[
              const SizedBox(height: 12),
              actionButton,
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildQrArea(Size qrBoxSize) {
    final isSyncingOrConnected =
        _isPeerSyncing || _completed || widget.service.isConnected;
    if (isSyncingOrConnected) {
      return Center(
        child: _buildSyncLoadingCard(
          icon: Icons.sports_esports_rounded,
          title: (_completed || widget.service.isConnected)
              ? '¡Joystick conectado! Entrando al Home VR…'
              : '¡Sincronizando Joystick!',
          subtitle:
              'Autenticando enlace Bluetooth LE y cargando el entorno 3D estereoscópico…',
        ),
      );
    }
    if (_invitation == null) {
      return Center(
        child: _busy
            ? _buildSyncLoadingCard(
                icon: Icons.bluetooth_searching_rounded,
                title: 'Preparando vínculo Bluetooth LE…',
                subtitle: 'Iniciando servicio del Visor VR y preparando conexión…',
              )
            : FilledButton.icon(
                onPressed: _start,
                icon: const Icon(Icons.bluetooth_searching),
                label: const Text('Activar vínculo Bluetooth'),
              ),
      );
    }
    if (widget.hasRegisteredPeer && !_showQrWhenRegistered) {
      return Center(
        child: _buildSyncLoadingCard(
          icon: Icons.bluetooth_connected_rounded,
          title: 'Sincronizando Joystick registrado…',
          subtitle:
              'Buscando tu mando vinculado en segundo plano para abrir el Home VR automáticamente.',
          actionButton: OutlinedButton.icon(
            onPressed: () => setState(() => _showQrWhenRegistered = true),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.cyanAccent,
              side: const BorderSide(color: Colors.cyanAccent),
              visualDensity: VisualDensity.compact,
            ),
            icon: const Icon(Icons.qr_code_2_rounded, size: 18),
            label: const Text('Mostrar código QR'),
          ),
        ),
      );
    }
    return Center(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: QrImageView(
          key: const ValueKey('ble-invitation-qr'),
          data: _invitation!.toUri().toString(),
          backgroundColor: Colors.white,
          size: math.max(
            1,
            math.min(qrBoxSize.width - 28, qrBoxSize.height - 28),
          ),
        ),
      ),
    );
  }

  Widget _buildInstructions({required bool compact}) {
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: compact ? 8 : 16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: const Color(0x1F00E5FF),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0x6600E5FF)),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.qr_code_scanner_rounded,
                  color: Colors.cyanAccent,
                  size: 18,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'PASO PREVIO AL VISOR · SINCRONIZACIÓN MUTUA CON EL JOYSTICK',
                    style: TextStyle(
                      color: Colors.cyanAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (widget.hasRegisteredPeer) ...[
            Container(
              padding: const EdgeInsets.all(10),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: const Color(0x2200E5FF),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0x8800E5FF)),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.bluetooth_connected_rounded,
                    color: Colors.cyanAccent,
                    size: 18,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Smartphone registrado detectado · Conectando en automático para pasar al Home…',
                      style: TextStyle(
                        color: Colors.cyanAccent,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          Text(
            '1. Abre VRlizate en el otro teléfono.\n'
            '2. Entra a «Emparejar Joystick» y abre la pestaña «Leer QR (Joystick)».\n'
            '3. Escanea este QR y la pantalla pasará sola al modo Visor VR.',
            style: TextStyle(fontSize: compact ? 14.5 : 17, height: 1.42),
          ),
          const SizedBox(height: 8),
          Text(
            'Al confirmar la conexión, este visor vuelve automáticamente al Home. '
            'Colócatelo: A elige y B cierra paneles o detiene el recorrido.',
            style: TextStyle(
              color: Colors.white70,
              fontSize: compact ? 12.5 : 13.5,
              height: 1.35,
            ),
          ),
          if (_invitation != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                (_isPeerSyncing || _completed || widget.service.isConnected)
                    ? 'Sincronizando con el mando y abriendo el Home VR…'
                    : 'Esperando al mando… No requiere red ni internet.',
                style: const TextStyle(
                  color: Colors.cyanAccent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.orangeAccent),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildModeTabBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: const BoxDecoration(
        color: Color(0xFF0C1428),
        border: Border(bottom: BorderSide(color: Color(0x2600E5FF))),
      ),
      child: Row(
        children: [
          Expanded(
            child: _PairingRoleTabPill(
              tabKey: const ValueKey('vr_pairing_tab_visor'),
              selected: !_scanQrTab,
              icon: Icons.qr_code_2_rounded,
              label: 'Mostrar QR (Visor)',
              accentColor: const Color(0xFF00E5FF),
              onTap: () => _selectTab(scanQr: false),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _PairingRoleTabPill(
              tabKey: const ValueKey('vr_pairing_tab_scan_qr'),
              selected: _scanQrTab,
              icon: Icons.qr_code_scanner_rounded,
              label: 'Leer QR (Joystick)',
              accentColor: const Color(0xFF34D399),
              onTap: () => _selectTab(scanQr: true),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVisorBody() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isPortrait = constraints.maxWidth < 560;
        if (isPortrait) {
          final qrHeight = math.min(
            constraints.maxWidth - 32,
            constraints.maxHeight * 0.45,
          );
          return Column(
            children: [
              SizedBox(
                height: qrHeight,
                width: constraints.maxWidth,
                child: _buildQrArea(Size(constraints.maxWidth - 32, qrHeight)),
              ),
              Expanded(child: _buildInstructions(compact: true)),
            ],
          );
        }
        return Row(
          children: [
            Expanded(
              child: _buildQrArea(
                Size(constraints.maxWidth / 2, constraints.maxHeight),
              ),
            ),
            Expanded(child: _buildInstructions(compact: false)),
          ],
        );
      },
    );
  }

  Widget _buildScannerTabBody() {
    return VrControllerPairingPage(
      key: const ValueKey('vr_pairing_embedded_scanner'),
      embedded: true,
      cameraFactory: widget.cameraFactory,
      supportedTransports: widget.scanSupportedTransports,
      controllerBuilder:
          widget.scanControllerBuilder ?? buildVrPairedController,
      customInviteBuilder: widget.customInviteBuilder,
      headerBannerBuilder: widget.scanHeaderBannerBuilder,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF080E1D),
    appBar: AppBar(
      title: const Text('Sincronizar Visor con Joystick'),
      actions: [
        TextButton(
          onPressed: () => widget.onCompleted(false),
          child: const Text('Volver al visor'),
        ),
      ],
    ),
    body: Column(
      children: [
        _buildModeTabBar(),
        Expanded(
          child: _scanQrTab ? _buildScannerTabBody() : _buildVisorBody(),
        ),
      ],
    ),
  );
}

class _PairingRoleTabPill extends StatelessWidget {
  const _PairingRoleTabPill({
    required this.tabKey,
    required this.selected,
    required this.icon,
    required this.label,
    required this.accentColor,
    required this.onTap,
  });

  final Key tabKey;
  final bool selected;
  final IconData icon;
  final String label;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: tabKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: selected
                ? accentColor.withValues(alpha: 0.18)
                : const Color(0xFF111A30),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? accentColor.withValues(alpha: 0.88)
                  : Colors.white12,
              width: selected ? 1.3 : 1.0,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? accentColor : Colors.white60,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? Colors.white : Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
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
