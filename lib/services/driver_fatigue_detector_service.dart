import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:audioplayers/audioplayers.dart';

class DriverFatigueDetectorService {
  static CameraController? _cameraController;
  static final FaceDetector _faceDetector = FaceDetector(
    options: FaceDetectorOptions(
      enableClassification: true,
      minFaceSize: 0.2,
      performanceMode: FaceDetectorMode.fast,
    ),
  );

  static final AudioPlayer _alertPlayer = AudioPlayer();
  static bool _isMonitoring = false;
  static bool _isProcessingFrame = false;
  static int _drowsyFrameCount = 0;
  static bool _isAlarmPlaying = false;

  /// Start background monitoring when trip starts
  static Future<void> startMonitoring() async {
    if (_isMonitoring) return;

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) return;

      final frontCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );

      _cameraController = CameraController(
        frontCamera,
        ResolutionPreset.low,
        enableAudio: false,
      );

      await _cameraController!.initialize();
      _isMonitoring = true;
      _drowsyFrameCount = 0;

      _cameraController!.startImageStream((CameraImage image) async {
        if (!_isMonitoring || _isProcessingFrame) return;
        _isProcessingFrame = true;

        try {
          final inputImage = _convertCameraImageToInputImage(image);
          if (inputImage != null) {
            final List<Face> faces = await _faceDetector.processImage(inputImage);
            _checkDrowsiness(faces);
          }
        } catch (e) {
          debugPrint("Fatigue detector error: $e");
        } finally {
          _isProcessingFrame = false;
        }
      });

      debugPrint("Driver Fatigue Background Service started.");
    } catch (e) {
      debugPrint("Failed to start fatigue detector: $e");
    }
  }

  /// Stop background monitoring when trip ends
  static Future<void> stopMonitoring() async {
    _isMonitoring = false;
    try {
      if (_isAlarmPlaying) {
        _isAlarmPlaying = false;
        await _alertPlayer.stop();
      }
      await _cameraController?.stopImageStream();
      await _cameraController?.dispose();
      _cameraController = null;
      debugPrint("Driver Fatigue Background Service stopped.");
    } catch (e) {
      debugPrint("Error stopping fatigue detector: $e");
    }
  }

  /// Check eye state and trigger alarm sound
  static void _checkDrowsiness(List<Face> faces) async {
    if (faces.isEmpty) return;

    for (Face face in faces) {
      double? leftEyeOpen = face.leftEyeOpenProbability;
      double? rightEyeOpen = face.rightEyeOpenProbability;

      if (leftEyeOpen != null && rightEyeOpen != null) {
        // If both eyes closed (< 0.3 probability)
        if (leftEyeOpen < 0.3 && rightEyeOpen < 0.3) {
          _drowsyFrameCount++;

          if (_drowsyFrameCount >= 4 && !_isAlarmPlaying) {
            _isAlarmPlaying = true;
            debugPrint("🚨 DROWSINESS DETECTED! Playing alarm sound...");
            try {
              await _alertPlayer.setReleaseMode(ReleaseMode.loop);
              await _alertPlayer.play(AssetSource('sounds/overspeed_alarm.mp3'));
            } catch (e) {
              debugPrint("Failed to play alarm sound: $e");
            }
          }
        } else {
          // Reset when eyes are open again
          if (_drowsyFrameCount > 0) _drowsyFrameCount--;
          if (_drowsyFrameCount == 0 && _isAlarmPlaying) {
            _isAlarmPlaying = false;
            await _alertPlayer.stop();
          }
        }
      }
    }
  }

  static InputImage? _convertCameraImageToInputImage(CameraImage image) {
    final allBytes = WriteBuffer();
    for (final Plane plane in image.planes) {
      allBytes.putUint8List(plane.bytes);
    }
    final bytes = allBytes.done().buffer.asUint8List();

    final imageSize = Size(image.width.toDouble(), image.height.toDouble());
    const imageRotation = InputImageRotation.rotation270deg;

    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: imageSize,
        rotation: imageRotation,
        format: InputImageFormat.nv21,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }
}