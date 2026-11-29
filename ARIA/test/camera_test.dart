import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:night_shift/data/camera_client.dart';
import 'package:night_shift/features/camera/camera_server.dart';

CameraStatus status(bool visible, int hiddenS) =>
    CameraStatus(faceVisible: visible, faceHidden: Duration(seconds: hiddenS), uptimeMs: 0);

void main() {
  test('parse: good payload, garbage rejected', () {
    final s = CameraStatus.parse({'face_visible': false, 'face_hidden_ms': 12000, 'uptime_ms': 5});
    expect(s.faceVisible, isFalse);
    expect(s.faceHidden, const Duration(seconds: 12));
    for (final bad in [
      null,
      [1],
      {'face_visible': 'no', 'face_hidden_ms': 0, 'uptime_ms': 0},
      {'face_visible': true, 'face_hidden_ms': -1, 'uptime_ms': 0},
      {'face_visible': true, 'uptime_ms': 0},
    ]) {
      expect(() => CameraStatus.parse(bad), throwsFormatException, reason: '$bad');
    }
  });

  test('cameraBase adds the default port only when missing', () {
    expect(cameraBase('10.0.0.5').toString(), 'http://10.0.0.5:8080');
    expect(cameraBase('10.0.0.5:9000').port, 9000);
  });

  test('FaceWatch: alarms at 10 s hidden, dismiss holds until the face is back', () {
    final w = FaceWatch();
    expect(w.update(status(false, 9)), isFalse);
    expect(w.update(status(false, 10)), isTrue);
    w.dismiss();
    expect(w.update(status(false, 30)), isFalse);
    expect(w.update(status(true, 0)), isFalse);
    expect(w.update(status(false, 11)), isTrue);
  });

  test('server: hidden timer, json and snapshot over real HTTP', () async {
    var now = DateTime(2026, 11, 29, 3);
    final server = CameraServer(clock: () => now);
    final port = await server.start(port: 0);
    addTearDown(server.close);
    final base = Uri.parse('http://127.0.0.1:$port');

    now = now.add(const Duration(seconds: 4));
    var j = jsonDecode((await http.get(base.replace(path: '/camera.json'))).body);
    expect(j, {'face_visible': false, 'face_hidden_ms': 4000, 'uptime_ms': 4000}); // never seen: counts from start

    server.reportFace(true);
    expect(CameraStatus.parse(jsonDecode((await http.get(base.replace(path: '/camera.json'))).body)).faceVisible, isTrue);
    server.reportFace(false);
    now = now.add(const Duration(seconds: 11));
    j = jsonDecode((await http.get(base.replace(path: '/camera.json'))).body);
    expect(j['face_hidden_ms'], 11000);

    expect((await http.get(base.replace(path: '/snapshot.jpg'))).statusCode, 404);
    server.jpeg = Uint8List.fromList([1, 2, 3]);
    final snap = await http.get(base.replace(path: '/snapshot.jpg'));
    expect(snap.headers['content-type'], 'image/jpeg');
    expect(snap.bodyBytes, [1, 2, 3]);
  });

  test('nv21ToJpeg: decodes to the right (rotated) size and colour', () {
    // 4x2 mid-grey frame: Y = 128, V/U = 128 (no colour).
    final frame = Uint8List.fromList([...List.filled(8, 128), ...List.filled(4, 128)]);
    final upright = img.decodeJpg(nv21ToJpeg((frame, 4, 2, 90)))!;
    expect((upright.width, upright.height), (2, 4));
    final p = upright.getPixel(1, 1);
    expect(p.r, closeTo(128, 6));
    expect(p.g, closeTo(128, 6));
  });

  test('pollCamera: an error is emitted and polling carries on', () async {
    var calls = 0;
    final client = MockClient((_) async => ++calls == 1
        ? http.Response('nope', 500)
        : http.Response('{"face_visible":true,"face_hidden_ms":0,"uptime_ms":1}', 200));
    final errors = <Object>[];
    final first = await pollCamera(Uri.parse('http://cam:8080'), client, every: Duration.zero)
        .handleError(errors.add)
        .first;
    expect(errors.single, isA<http.ClientException>());
    expect(first.faceVisible, isTrue);
    expect(calls, 2);
  });
}
