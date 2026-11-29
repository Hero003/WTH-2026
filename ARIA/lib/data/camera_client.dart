import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../core/settings.dart';
import '../features/camera/camera_server.dart';

/// What the crib camera phone reports (see [CameraServer]).
class CameraStatus {
  const CameraStatus({required this.faceVisible, required this.faceHidden, required this.uptimeMs});

  final bool faceVisible;
  final Duration faceHidden;

  /// Changes every reply: used to refetch the snapshot.
  final int uptimeMs;

  /// Throws [FormatException] on anything but the expected payload.
  static CameraStatus parse(Object? j) {
    if (j case {'face_visible': final bool v, 'face_hidden_ms': final int h, 'uptime_ms': final int up} when h >= 0) {
      return CameraStatus(faceVisible: v, faceHidden: Duration(milliseconds: h), uptimeMs: up);
    }
    throw const FormatException('unexpected camera payload');
  }
}

/// Base URL of the camera phone; a bare IP gets the default port.
Uri cameraBase(String host) {
  final u = Uri.parse('http://$host');
  return u.hasPort ? u : u.replace(port: cameraPort);
}

/// Polls `/camera.json` once a second. Errors (unreachable, bad payload) are emitted and polling continues.
Stream<CameraStatus> pollCamera(Uri base, http.Client client, {Duration every = const Duration(seconds: 1)}) async* {
  while (true) {
    try {
      final res = await client.get(base.replace(path: '/camera.json')).timeout(const Duration(milliseconds: 900));
      if (res.statusCode != 200) throw http.ClientException('HTTP ${res.statusCode}', res.request?.url);
      yield CameraStatus.parse(jsonDecode(res.body));
    } catch (e) {
      yield* Stream<CameraStatus>.error(e);
    }
    await Future<void>.delayed(every);
  }
}

/// Never emits when no camera address is set.
final cameraStatusProvider = StreamProvider<CameraStatus>((ref) {
  final ip = ref.watch(settingsProvider.select((s) => s.cameraIp));
  if (ip.isEmpty) return const Stream.empty();
  final client = http.Client();
  ref.onDispose(client.close);
  return pollCamera(cameraBase(ip), client);
});

/// Face out of view this long = alarm (pillow or blanket over the head, or rolled face down).
const faceHiddenAlarmAfter = Duration(seconds: 10);

/// Pure rule: due once the face has been hidden for [faceHiddenAlarmAfter];
/// a dismissed alarm stays quiet until the face is seen again.
class FaceWatch {
  var _dismissed = false;

  bool update(CameraStatus c) {
    if (c.faceVisible) _dismissed = false;
    return !c.faceVisible && c.faceHidden >= faceHiddenAlarmAfter && !_dismissed;
  }

  void dismiss() => _dismissed = true;
}

final faceCoveredAlarmProvider = NotifierProvider<FaceCoveredAlarm, bool>(FaceCoveredAlarm.new);

class FaceCoveredAlarm extends Notifier<bool> {
  final _watch = FaceWatch();

  @override
  bool build() {
    ref.listen(cameraStatusProvider, (_, next) => next.whenData((c) => state = _watch.update(c)));
    return false;
  }

  void dismiss() {
    _watch.dismiss();
    state = false;
  }
}
