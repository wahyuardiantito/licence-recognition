import 'dart:io';

import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

class FaceDetectionResult {
  const FaceDetectionResult({
    required this.isReady,
    required this.message,
    required this.faceCount,
  });

  final bool isReady;
  final String message;
  final int faceCount;
}

class FaceDetectionService {
  FaceDetectionService()
      : _detector = FaceDetector(
          options: FaceDetectorOptions(
            performanceMode: FaceDetectorMode.accurate,
            enableLandmarks: true,
            enableClassification: true,
            enableTracking: false,
            minFaceSize: 0.18,
          ),
        );

  final FaceDetector _detector;

  Future<FaceDetectionResult> analyze(File imageFile) async {
    final inputImage = InputImage.fromFile(imageFile);
    final faces = await _detector.processImage(inputImage);

    if (faces.isEmpty) {
      return const FaceDetectionResult(
        isReady: false,
        message: 'Wajah tidak terdeteksi',
        faceCount: 0,
      );
    }
    if (faces.length > 1) {
      return FaceDetectionResult(
        isReady: false,
        message: 'Lebih dari satu wajah terdeteksi',
        faceCount: faces.length,
      );
    }

    final face = faces.single;
    final width = face.boundingBox.width;
    final height = face.boundingBox.height;
    if (width < 120 || height < 120) {
      return FaceDetectionResult(
        isReady: false,
        message: 'Wajah terlalu kecil atau terlalu jauh',
        faceCount: faces.length,
      );
    }

    final yaw = face.headEulerAngleY?.abs() ?? 0;
    final pitch = face.headEulerAngleX?.abs() ?? 0;
    if (yaw > 25 || pitch > 25) {
      return FaceDetectionResult(
        isReady: false,
        message: 'Luruskan wajah menghadap kamera',
        faceCount: faces.length,
      );
    }

    return FaceDetectionResult(
      isReady: true,
      message: 'Wajah siap untuk tahap embedding FaceNet',
      faceCount: faces.length,
    );
  }

  void close() => _detector.close();
}
