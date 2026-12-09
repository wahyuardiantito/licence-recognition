import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

class FaceDetectionResult {
  const FaceDetectionResult({
    required this.isReady,
    required this.message,
    required this.faceCount,
    this.embedding,
  });

  final bool isReady;
  final String message;
  final int faceCount;
  final List<double>? embedding;
}

class FaceDetectionService {
  // The float FaceNet-512 model outputs signed, L2-normalizable embeddings, so
  // automatic identity matching is enabled again. The threshold below must be
  // recalibrated with genuine/impostor photo pairs before production use.
  static const bool supportsAutomaticIdentityMatching = true;

  static const String modelAsset = 'assets/models/facenet_512.tflite';
  static const String modelVersion = 'facenet-512-v1';
  static const String preprocessingVersion = 'prewhiten-v1';
  static const int inputSize = 160;
  static const int embeddingDimension = 512;

  // Reference geometry for a 160x160 aligned face. The eye template is the
  // MTCNN 112x112 landmark template scaled by 160 / 112.
  static const double _referenceEyeMidpointX = 79.9;
  static const double _referenceEyeMidpointY = 73.7;
  static const double _referenceEyeDistance = 50.3;
  static const double _bboxCropMargin = 1.25;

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
  Interpreter? _interpreter;
  Future<Interpreter>? _interpreterFuture;

  Future<Interpreter> _getInterpreter() {
    if (_interpreter != null) return Future.value(_interpreter);
    return _interpreterFuture ??= Interpreter.fromAsset(
      modelAsset,
      options: InterpreterOptions()..threads = 2,
    ).then((interpreter) {
      // Interpreter.fromAsset builds the interpreter but does not allocate its
      // tensors, so shapes and types must not be inspected before this call.
      interpreter.allocateTensors();
      _interpreter = interpreter;
      return interpreter;
    });
  }

  Future<FaceDetectionResult> analyze(
    File imageFile, {
    bool generateEmbedding = false,
  }) async {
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

    if (!generateEmbedding) {
      return FaceDetectionResult(
        isReady: true,
        message: 'Wajah memenuhi pemeriksaan kualitas',
        faceCount: faces.length,
      );
    }

    try {
      final embedding = await _createEmbedding(imageFile, face);
      return FaceDetectionResult(
        isReady: true,
        message: 'Embedding FaceNet berhasil dibuat',
        faceCount: faces.length,
        embedding: embedding,
      );
    } catch (error) {
      debugPrint('FaceNet embedding failed: $error');
      return FaceDetectionResult(
        isReady: false,
        message: 'Embedding FaceNet gagal dibuat',
        faceCount: faces.length,
      );
    }
  }

  Future<List<double>> _createEmbedding(File imageFile, Face face) async {
    final decoded = img.decodeImage(await imageFile.readAsBytes());
    if (decoded == null) throw const FormatException('Invalid face image');
    final oriented = img.bakeOrientation(decoded);

    final input = _buildModelInput(oriented, face);
    final interpreter = await _getInterpreter();
    _validateTensors(interpreter);

    final output = List.generate(
      1,
      (_) => List<double>.filled(embeddingDimension, 0.0),
      growable: false,
    );
    interpreter.run(input.reshape<double>([1, inputSize, inputSize, 3]), output);
    return _l2Normalize(output.first);
  }

  Float32List _buildModelInput(img.Image source, Face face) {
    final leftEye = face.landmarks[FaceLandmarkType.leftEye]?.position;
    final rightEye = face.landmarks[FaceLandmarkType.rightEye]?.position;

    final Float32List pixels;
    if (leftEye != null && rightEye != null) {
      // Order the eyes by image x-coordinate so the reference vector always
      // points left-to-right, regardless of the landmark naming convention.
      final firstEye = leftEye.x <= rightEye.x ? leftEye : rightEye;
      final secondEye = leftEye.x <= rightEye.x ? rightEye : leftEye;
      final eyeDx = (secondEye.x - firstEye.x).toDouble();
      final eyeDy = (secondEye.y - firstEye.y).toDouble();
      final eyeDistance = math.sqrt(eyeDx * eyeDx + eyeDy * eyeDy);
      pixels = eyeDistance >= 8
          ? _sampleAligned(source, firstEye, secondEye)
          : _sampleBoundingBox(source, face.boundingBox);
    } else {
      pixels = _sampleBoundingBox(source, face.boundingBox);
    }

    _prewhiten(pixels);
    return pixels;
  }

  Float32List _sampleAligned(
    img.Image source,
    math.Point<int> leftEye,
    math.Point<int> rightEye,
  ) {
    final eyeDx = (rightEye.x - leftEye.x).toDouble();
    final eyeDy = (rightEye.y - leftEye.y).toDouble();
    final eyeDistance = math.sqrt(eyeDx * eyeDx + eyeDy * eyeDy);
    final angle = math.atan2(eyeDy, eyeDx);
    final cosAngle = math.cos(angle);
    final sinAngle = math.sin(angle);
    final scale = _referenceEyeDistance / eyeDistance;
    final midpointX = (leftEye.x + rightEye.x) / 2.0;
    final midpointY = (leftEye.y + rightEye.y) / 2.0;

    final output = Float32List(inputSize * inputSize * 3);
    var offset = 0;
    for (var y = 0; y < inputSize; y++) {
      final targetY = (y - _referenceEyeMidpointY) / scale;
      for (var x = 0; x < inputSize; x++) {
        final targetX = (x - _referenceEyeMidpointX) / scale;
        final sourceX =
            targetX * cosAngle - targetY * sinAngle + midpointX;
        final sourceY =
            targetX * sinAngle + targetY * cosAngle + midpointY;
        _writeSample(source, sourceX, sourceY, output, offset);
        offset += 3;
      }
    }
    return output;
  }

  Float32List _sampleBoundingBox(img.Image source, Rect bounds) {
    final side = math.max(bounds.width, bounds.height) * _bboxCropMargin;
    final centerX = bounds.center.dx;
    final centerY = bounds.center.dy;
    final pixelStep = side / inputSize;

    final output = Float32List(inputSize * inputSize * 3);
    var offset = 0;
    for (var y = 0; y < inputSize; y++) {
      final sourceY = centerY + (y + 0.5 - inputSize / 2) * pixelStep;
      for (var x = 0; x < inputSize; x++) {
        final sourceX = centerX + (x + 0.5 - inputSize / 2) * pixelStep;
        _writeSample(source, sourceX, sourceY, output, offset);
        offset += 3;
      }
    }
    return output;
  }

  void _writeSample(
    img.Image source,
    double x,
    double y,
    Float32List output,
    int offset,
  ) {
    final maxX = (source.width - 1).toDouble();
    final maxY = (source.height - 1).toDouble();
    final clampedX = x.clamp(0.0, maxX).toDouble();
    final clampedY = y.clamp(0.0, maxY).toDouble();
    final x0 = clampedX.floor();
    final y0 = clampedY.floor();
    final x1 = math.min(x0 + 1, source.width - 1);
    final y1 = math.min(y0 + 1, source.height - 1);
    final fx = clampedX - x0;
    final fy = clampedY - y0;

    final p00 = source.getPixel(x0, y0);
    final p10 = source.getPixel(x1, y0);
    final p01 = source.getPixel(x0, y1);
    final p11 = source.getPixel(x1, y1);

    double blend(num v00, num v10, num v01, num v11) {
      final top = v00.toDouble() * (1 - fx) + v10.toDouble() * fx;
      final bottom = v01.toDouble() * (1 - fx) + v11.toDouble() * fx;
      return top * (1 - fy) + bottom * fy;
    }

    output[offset] = blend(p00.r, p10.r, p01.r, p11.r);
    output[offset + 1] = blend(p00.g, p10.g, p01.g, p11.g);
    output[offset + 2] = blend(p00.b, p10.b, p01.b, p11.b);
  }

  // FaceNet preprocessing ("prewhiten"): per-image mean/std over all RGB
  // samples, with the same std floor used by the reference implementation.
  void _prewhiten(Float32List pixels) {
    var sum = 0.0;
    for (final value in pixels) {
      sum += value;
    }
    final mean = sum / pixels.length;

    var variance = 0.0;
    for (final value in pixels) {
      final centered = value - mean;
      variance += centered * centered;
    }
    var std = math.sqrt(variance / pixels.length);
    final minStd = 1.0 / math.sqrt(pixels.length.toDouble());
    if (std < minStd) std = minStd;

    for (var i = 0; i < pixels.length; i++) {
      pixels[i] = (pixels[i] - mean) / std;
    }
  }

  void _validateTensors(Interpreter interpreter) {
    final input = interpreter.getInputTensor(0);
    final output = interpreter.getOutputTensor(0);
    if (input.type != TensorType.float32 ||
        output.type != TensorType.float32) {
      throw StateError('FaceNet model must expose float32 tensors');
    }
    if (input.shape.length != 4 ||
        input.shape[0] != 1 ||
        input.shape[1] != inputSize ||
        input.shape[2] != inputSize ||
        input.shape[3] != 3) {
      throw StateError('Unexpected FaceNet input shape: ${input.shape}');
    }
    if (output.shape.length != 2 ||
        output.shape[0] != 1 ||
        output.shape[1] != embeddingDimension) {
      throw StateError('Unexpected FaceNet output shape: ${output.shape}');
    }
  }

  List<double> _l2Normalize(List<double> embedding) {
    var sum = 0.0;
    for (final value in embedding) {
      sum += value * value;
    }
    final norm = math.sqrt(sum);
    if (!norm.isFinite || norm <= 1e-12) {
      throw StateError('FaceNet produced an invalid embedding');
    }
    return List<double>.generate(
      embedding.length,
      (index) => embedding[index] / norm,
      growable: false,
    );
  }

  void close() {
    _detector.close();
    final interpreterFuture = _interpreterFuture;
    if (interpreterFuture != null) {
      interpreterFuture.then<void>(
        (interpreter) => interpreter.close(),
        onError: (_) {},
      );
    }
  }
}
