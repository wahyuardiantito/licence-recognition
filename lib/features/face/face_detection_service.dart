import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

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

  static const int _inputSize = 160;
  static const int _embeddingSize = 512;

  double? _outputScale;
  int _outputZeroPoint = 0;

  Future<Interpreter> _getInterpreter() {
    if (_interpreter != null) return Future.value(_interpreter);
    return _interpreterFuture ??= Interpreter.fromAsset(
      'assets/models/facenet.tflite',
      options: InterpreterOptions()..threads = 2,
    ).then((interpreter) {
      try {
        final outputTensor = interpreter.getOutputTensor(0);
        final outputParams = outputTensor.params;
        if (outputTensor.type != TensorType.uint8 ||
            outputTensor.shape.last != _embeddingSize) {
          throw StateError(
            'Unsupported FaceNet output tensor: '
            '${outputTensor.type} ${outputTensor.shape}',
          );
        }
        if (!outputParams.scale.isFinite || outputParams.scale <= 0) {
          throw StateError('Invalid FaceNet output quantization scale');
        }
        _outputScale = outputParams.scale;
        _outputZeroPoint = outputParams.zeroPoint;
      } catch (_) {
        interpreter.close();
        rethrow;
      }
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
      final embedding = await _createEmbedding(imageFile, face.boundingBox);
      return FaceDetectionResult(
        isReady: true,
        message: 'Embedding FaceNet berhasil dibuat',
        faceCount: faces.length,
        embedding: embedding,
      );
    } catch (_) {
      return FaceDetectionResult(
        isReady: false,
        message: 'Embedding FaceNet gagal dibuat',
        faceCount: faces.length,
      );
    }
  }

  Future<List<double>> _createEmbedding(
    File imageFile,
    Rect faceBounds,
  ) async {
    final decoded = img.decodeImage(await imageFile.readAsBytes());
    if (decoded == null) throw const FormatException('Invalid face image');
    final oriented = img.bakeOrientation(decoded);

    final cropSide =
        (math.max(faceBounds.width, faceBounds.height) * 1.25)
            .round()
            .clamp(1, math.max(oriented.width, oriented.height))
            .toInt();
    final left = (faceBounds.center.dx - cropSide / 2)
        .floor()
        .clamp(0, oriented.width - 1)
        .toInt();
    final top = (faceBounds.center.dy - cropSide / 2)
        .floor()
        .clamp(0, oriented.height - 1)
        .toInt();
    final cropWidth = math.min(cropSide, oriented.width - left);
    final cropHeight = math.min(cropSide, oriented.height - top);
    final faceCrop = img.copyCrop(
      oriented,
      x: left,
      y: top,
      width: cropWidth,
      height: cropHeight,
    );
    final resized = img.copyResize(
      faceCrop,
      width: _inputSize,
      height: _inputSize,
      interpolation: img.Interpolation.linear,
    );

    final inputBuffer = Uint8List(_inputSize * _inputSize * 3);
    var offset = 0;
    for (var y = 0; y < _inputSize; y++) {
      for (var x = 0; x < _inputSize; x++) {
        final pixel = resized.getPixel(x, y);
        inputBuffer[offset++] = pixel.r.toInt();
        inputBuffer[offset++] = pixel.g.toInt();
        inputBuffer[offset++] = pixel.b.toInt();
      }
    }

    final output = List.generate(
      1,
      (_) => List<int>.filled(_embeddingSize, 0),
    );
    (await _getInterpreter()).run(
      inputBuffer.reshape([1, _inputSize, _inputSize, 3]),
      output,
    );
    final outputScale = _outputScale;
    if (outputScale == null) {
      throw StateError('FaceNet output quantization is not initialized');
    }
    final embedding = output.first
        .map((value) => (value - _outputZeroPoint) * outputScale)
        .toList(growable: false);

    var squaredNorm = 0.0;
    for (final value in embedding) {
      if (!value.isFinite) throw const FormatException('Invalid face embedding');
      squaredNorm += value * value;
    }
    if (squaredNorm <= 0) {
      throw const FormatException('Degenerate face embedding');
    }
    return embedding;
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
