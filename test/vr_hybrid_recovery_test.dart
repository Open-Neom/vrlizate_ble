import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vrlizate_ble/vrlizate_ble.dart';
import 'package:vrlizate_joystick/vrlizate_joystick.dart';

// Paired in-memory BLE endpoints. The UDP receiver can go offline without
// disconnecting this test channel. We measure client resends only.
class _FakeBle implements VrControllerLink {
  late _FakeBle peer;
  bool legacy = false;
  final frames = StreamController<Object?>();
  final sent = <Object>[];
  @override
  Stream<Object?> get messages => frames.stream;
  @override
  bool get isOpen => true;
  @override
  void add(Object data) {
    if (legacy && data is String) {
      final payload = jsonDecode(data) as Map<String, dynamic>;
      payload.remove('fastTelemetryV1');
      data = jsonEncode(payload);
    }
    sent.add(data);
    peer.frames.add(data);
  }

  @override
  Future<void> close([int? code, String? reason]) async {}
}

Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 100 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 15));
  }
  expect(condition(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final (legacy, telemetry) in [
    (true, false),
    (false, false),
    (false, true),
  ]) {
    test(
      'UDP local se interrumpe al soltar A, telemetría=$telemetry, anterior=$legacy',
      () async {
        const caps = {
          'wifiOn': true,
          'wifi5': true,
          'freqMhz': 5180,
          'maxHz': 120,
          'gyro': true,
        };
        final up = _FakeBle(), down = _FakeBle();
        down.legacy = legacy;
        up.peer = down;
        down.peer = up;
        final receiver = VrRemoteControllerService();
        final host = VrHybridBleUdpHostLink(
          bleLink: down,
          sessionToken: receiver.sessionToken,
          localCapabilitiesSummary: caps,
          overrideLanIps: const ['127.0.0.1'],
          bindAddress: InternetAddress.loopbackIPv4,
        );
        final joy = VrHybridBleUdpClientLink(
          bleLink: up,
          sessionToken: receiver.sessionToken,
          localCapabilitiesSummary: caps,
          bindAddress: InternetAddress.loopbackIPv4,
        );
        final sub = joy.messages.listen((_) {});
        addTearDown(() async {
          await sub.cancel();
          await joy.close();
          await host.close();
          receiver.dispose();
          await down.frames.close();
          await up.frames.close();
        });
        expect(
          receiver.attachControllerLink(
            host,
            sessionToken: receiver.sessionToken,
          ),
          true,
        );
        await _until(() => joy.isUdpActive);
        expect(joy.supportsFastVision, !legacy);
        expect(joy.linkQualityListenable.value.rttMs, isNotNull);
        joy.add(jsonEncode({'sequence': 1, 'stickX': .5, 'btnA': true}));
        await _until(() => receiver.latestState.btnA);
        final vision = <String, Object?>{
          'type': 'vrlizate.visionTelemetry',
          'handFrameUs': 3500,
          'handConfidence': .9,
          'joystickCameraRole': 'front_upper',
        };
        expect(
          joy.trySendVision({...vision, 'joystickMiniFrame': 'omit'}),
          isFalse,
        );
        expect(joy.trySendVision({...vision, 'extra': 'x' * 1200}), isFalse);
        expect(joy.trySendVision({...vision, 'type': 'control'}), isFalse);
        expect(joy.trySendVision(vision), !legacy);
        if (legacy) {
          expect(host.linkQualityListenable.value.rttMs, isNull);
        } else {
          await _until(
            () => receiver.latestState.joystickCameraRole == 'front_upper',
          );
          expect(receiver.latestState.handConfidence, closeTo(.9, .001));
          expect(receiver.latestState.btnA, isTrue);
          expect(
            up.sent.whereType<String>().any(
              (s) => s.contains('visionTelemetry'),
            ),
            isFalse,
          );
          await _until(() => host.linkQualityListenable.value.rttMs != null);
          final quality = host.linkQualityListenable.value;
          expect(quality.rttMs, inInclusiveRange(0, 60));
          expect(quality.oneWayEstimateMs, quality.rttMs! / 2);
        }
        // Telemetry may travel over BLE while controls still use UDP. Only
        // an accepted BLE state may invalidate an active UDP estimate.
        if (!legacy && !telemetry) {
          up.add(
            jsonEncode({
              'type': 'vrlizate.visionTelemetry',
              'handFrameUs': null,
            }),
          );
          await _until(() => receiver.latestState.handConfidence == null);
          expect(host.linkQualityListenable.value.rttMs, isNotNull);
          up.add(jsonEncode({'sequence': 2, 'stickX': .5, 'btnA': false}));
          await _until(() => !receiver.latestState.btnA);
          expect(host.linkQualityListenable.value.rttMs, isNull);
          expect(host.linkQualityListenable.value.oneWayEstimateMs, isNull);
          joy.add(jsonEncode({'sequence': 3, 'stickX': .5, 'btnA': true}));
          await _until(() => receiver.latestState.btnA);
        }
        // Stop the UDP receiver and observe the simulated BLE outbox.
        await host.close();
        expect(joy.isUdpActive, true);
        up.sent.clear();
        joy.add(jsonEncode({'sequence': 4, 'stickX': .5, 'btnA': false}));
        if (telemetry) {
          joy.add(
            jsonEncode({
              'type': 'vrlizate.visionTelemetry',
              'handConfidence': .8,
            }),
          );
        }
        await _until(() => !joy.isUdpActive);
        expect(joy.supportsFastVision, isFalse);
        expect(joy.linkQualityListenable.value.rttMs, isNull);
        expect(joy.smoothedRttMs, isNull);
        final recovered = up.sent
            .whereType<String>()
            .map(jsonDecode)
            .where((p) => p['sequence'] == 4 && p['btnA'] == false)
            .length;
        final signals = up.sent
            .whereType<String>()
            .map(jsonDecode)
            .where((p) => p['type'] == 'vrlizate.visionTelemetry')
            .length;
        expect(signals, telemetry ? 1 : 0);
        expect(recovered, 1);
      },
    );
  }
}
