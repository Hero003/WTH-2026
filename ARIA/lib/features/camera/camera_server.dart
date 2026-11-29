import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Port the crib camera phone serves on. The parent phone polls it like the ESP32.
const cameraPort = 8080;

/// HTTP side of the crib camera phone:
///   GET /camera.json  -> {"face_visible":true,"face_hidden_ms":0,"uptime_ms":12345}
///   GET /snapshot.jpg -> latest frame (404 until the first one)
/// Detection only feeds [reportFace]; if frames stop arriving, face_hidden_ms keeps growing,
/// so a frozen camera ends in an alarm rather than silence.
class CameraServer {
  CameraServer({DateTime Function()? clock}) : _now = clock ?? DateTime.now {
    _startedAt = _now();
  }

  final DateTime Function() _now;
  late final DateTime _startedAt;
  DateTime? _lastFace;
  bool _faceVisible = false;
  HttpServer? _server;

  /// Latest JPEG frame, already upright.
  Uint8List? jpeg;

  bool get faceVisible => _faceVisible;

  /// Time since a face was last seen (since start if never).
  Duration get faceHidden => _faceVisible ? Duration.zero : _now().difference(_lastFace ?? _startedAt);

  void reportFace(bool visible) {
    _faceVisible = visible;
    if (visible) _lastFace = _now();
  }

  Map<String, Object> status() => {
        'face_visible': _faceVisible,
        'face_hidden_ms': faceHidden.inMilliseconds,
        'uptime_ms': _now().difference(_startedAt).inMilliseconds,
      };

  /// Binds on all interfaces; returns the bound port.
  Future<int> start({int port = cameraPort}) async {
    final server = _server = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
    server.listen(_handle);
    return server.port;
  }

  Future<void> close() async => _server?.close(force: true);

  void _handle(HttpRequest req) {
    final res = req.response..headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    final frame = jpeg;
    switch (req.uri.path) {
      case '/camera.json':
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode(status()));
      case '/snapshot.jpg' when frame != null:
        res.headers.contentType = ContentType('image', 'jpeg');
        res.add(frame);
      default:
        res.statusCode = HttpStatus.notFound;
    }
    res.close();
  }
}

/// Converts a tightly packed NV21 camera frame (Y plane, then interleaved V/U at half resolution)
/// to an upright JPEG. Run it in `compute`: it touches every pixel.
Uint8List nv21ToJpeg((Uint8List, int, int, int) frame) {
  final (bytes, w, h, rotation) = frame;
  final out = img.Image(width: w, height: h);
  final uv = w * h;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final yy = bytes[y * w + x];
      final i = uv + (y >> 1) * w + (x & ~1);
      final v = bytes[i] - 128, u = bytes[i + 1] - 128;
      out.setPixelRgb(
        x,
        y,
        (yy + 1.402 * v).round().clamp(0, 255),
        (yy - 0.344 * u - 0.714 * v).round().clamp(0, 255),
        (yy + 1.772 * u).round().clamp(0, 255),
      );
    }
  }
  return img.encodeJpg(rotation == 0 ? out : img.copyRotate(out, angle: rotation), quality: 70);
}
