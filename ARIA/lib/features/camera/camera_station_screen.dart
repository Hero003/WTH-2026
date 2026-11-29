import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import '../../core/clay/clay_widgets.dart';
import '../../core/urgent.dart';
import 'camera_server.dart';

/// Turns this phone into the crib camera: watches for the baby's face on-device and serves the
/// result to the parent's phone over Wi-Fi. Stays open, screen on, while it watches.
class CameraStationScreen extends StatefulWidget {
  const CameraStationScreen({super.key});

  @override
  State<CameraStationScreen> createState() => _CameraStationScreenState();
}

class _CameraStationScreenState extends State<CameraStationScreen> {
  final _server = CameraServer();
  final _faces = FaceDetector(options: FaceDetectorOptions(minFaceSize: 0.05));
  CameraController? _cam;
  var _rotation = 0;
  var _busy = false;
  var _lastDetect = DateTime(0), _lastJpeg = DateTime(0);
  String? _error;
  List<String> _ips = const [];

  @override
  void initState() {
    super.initState();
    keepScreenOn(true);
    _start();
  }

  Future<void> _start() async {
    try {
      await _server.start();
      final ips = [
        for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4))
          for (final a in i.addresses)
            if (!a.isLoopback) a.address,
      ];
      final cams = await availableCameras();
      if (cams.isEmpty) throw CameraException('none', 'This phone has no camera');
      final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
      final cam = CameraController(back, ResolutionPreset.low,
          enableAudio: false, imageFormatGroup: ImageFormatGroup.nv21);
      await cam.initialize();
      if (!mounted) return cam.dispose();
      _rotation = back.sensorOrientation;
      await cam.startImageStream(_onFrame);
      setState(() {
        _cam = cam;
        _ips = ips;
      });
    } on CameraException catch (e) {
      if (mounted) setState(() => _error = e.description ?? e.code);
    } on SocketException catch (e) {
      if (mounted) setState(() => _error = 'Could not open port $cameraPort: ${e.message}');
    }
  }

  Future<void> _onFrame(CameraImage f) async {
    final now = DateTime.now();
    // ~2 checks a second is plenty for a 10 s rule and keeps the phone cool.
    if (_busy || now.difference(_lastDetect) < const Duration(milliseconds: 500)) return;
    _busy = true;
    _lastDetect = now;
    final bytes = f.planes.first.bytes;
    try {
      final found = await _faces.processImage(InputImage.fromBytes(
        bytes: bytes,
        metadata: InputImageMetadata(
          size: Size(f.width.toDouble(), f.height.toDouble()),
          rotation: InputImageRotationValue.fromRawValue(_rotation) ?? InputImageRotation.rotation0deg,
          format: InputImageFormat.nv21,
          bytesPerRow: f.planes.first.bytesPerRow,
        ),
      ));
      _server.reportFace(found.isNotEmpty);
      if (now.difference(_lastJpeg) >= const Duration(seconds: 1)) {
        _lastJpeg = now;
        _server.jpeg = await compute(nv21ToJpeg, (bytes, f.width, f.height, _rotation));
      }
      if (mounted) setState(() {});
    } catch (e) {
      // A failed check counts as "face not seen"; the hidden timer keeps running.
      debugPrint('face check failed: $e');
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    keepScreenOn(false);
    final cam = _cam;
    if (cam != null) cam.stopImageStream().whenComplete(cam.dispose);
    _faces.close();
    _server.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final cam = _cam;
    final hidden = _server.faceHidden.inSeconds;
    return Scaffold(
      appBar: AppBar(title: const Text('Crib camera')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (_error != null)
          ClayAlert(tone: ClayTone.error, text: 'Camera not running: $_error')
        else if (cam == null)
          const Center(child: CircularProgressIndicator())
        else ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(aspectRatio: 1 / cam.value.aspectRatio, child: CameraPreview(cam)),
          ),
          const SizedBox(height: 16),
          Text(_server.faceVisible ? 'Face visible' : 'Face hidden $hidden s', style: text.headlineSmall),
          const SizedBox(height: 8),
          ClayCard(
            child: Text(
              _ips.isEmpty
                  ? 'Connect this phone to Wi-Fi.'
                  : 'On the parent phone, open Settings → Crib camera and enter ${_ips.join(' or ')}',
              style: text.bodyLarge,
            ),
          ),
          const SizedBox(height: 8),
          Text('Keep this screen open and the phone plugged in. Point it at the baby\'s face.',
              style: text.bodySmall),
        ],
      ]),
    );
  }
}
