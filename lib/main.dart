import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:platrecognition/app/app_brand.dart';
import 'package:platrecognition/app/app_config.dart';
import 'package:platrecognition/app/app_splash_page.dart';
import 'package:platrecognition/app/server_config.dart';
import 'package:platrecognition/features/admin/admin_page.dart';
import 'package:platrecognition/features/auth/auth_storage.dart';
import 'package:platrecognition/features/auth/login_page.dart';
import 'package:platrecognition/features/face/face_detection_service.dart';
import 'package:platrecognition/features/gate/gate_api.dart';
import 'package:platrecognition/features/gate/gate_models.dart';
import 'package:platrecognition/features/pilot/pilot_admin_page.dart';
import 'package:platrecognition/features/pilot/pilot_database.dart';
import 'package:platrecognition/features/pilot/pilot_face_match_policy.dart';
import 'package:platrecognition/features/pilot/pilot_face_similarity.dart';
import 'package:platrecognition/features/pilot/pilot_face_template_store.dart';
import 'package:platrecognition/features/pilot/pilot_login_page.dart';
import 'package:platrecognition/features/plate/plate_text_parser.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:uuid/uuid.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LprApp());
}

ThemeData _buildAppTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final colorScheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF147D72),
    brightness: brightness,
  );

  return ThemeData(
    brightness: brightness,
    colorScheme: colorScheme,
    scaffoldBackgroundColor:
        isDark ? const Color(0xFF111816) : const Color(0xFFF2F5F3),
    useMaterial3: true,
    fontFamily: 'Roboto',
    appBarTheme: AppBarTheme(
      backgroundColor: isDark ? const Color(0xFF111816) : const Color(0xFFF2F5F3),
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      elevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: isDark ? const Color(0xFF1B2421) : Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colorScheme.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colorScheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
      ),
    ),
    cardTheme: CardTheme(
      elevation: 0,
      color: isDark ? const Color(0xFF1B2421) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
    ),
  );
}

class LprApp extends StatefulWidget {
  const LprApp({super.key});

  @override
  State<LprApp> createState() => _LprAppState();
}

class _LprAppState extends State<LprApp> {
  final AuthStorage _storage = AuthStorage();
  final GateApi _gateApi = GateApi();
  final ServerConfig _serverConfig = ServerConfig();
  String? _token;
  String? _role;
  String _displayName = '';
  bool _isCheckingSession = true;
  bool _isPilotMode = false;
  PilotAccount? _pilotAccount;
  bool _showSplash = true;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    // Baca URL server tersimpan sebelum memverifikasi sesi.
    AppConfig.baseUrl = await _serverConfig.readBaseUrl();
    final token = await _storage.readToken();
    if (!mounted) return;
    if (token == null) {
      setState(() {
        _token = null;
        _role = null;
        _isCheckingSession = false;
      });
      return;
    }

    try {
      final profile = await _gateApi.readCurrentUser(token);
      final role = profile['role'] as String?;
      if (role != 'operator' && role != 'registry_admin') {
        await _storage.clear();
        if (!mounted) return;
        setState(() {
          _token = null;
          _role = null;
          _isCheckingSession = false;
        });
        return;
      }
      await _storage.writeSession(
        token: token,
        role: role!,
        username: profile['username'] as String?,
        displayName: profile['display_name'] as String?,
      );
      if (!mounted) return;
      setState(() {
        _token = token;
        _role = role;
        _displayName = profile['display_name'] as String? ?? '';
        _isCheckingSession = false;
      });
    } catch (_) {
      await _storage.clear();
      if (!mounted) return;
      setState(() {
        _token = null;
        _role = null;
        _isCheckingSession = false;
      });
    }
  }

  Future<void> _authenticate(String token) async {
    try {
      final profile = await _gateApi.readCurrentUser(token);
      final role = profile['role'] as String?;
      if (role != 'operator' && role != 'registry_admin') {
        await _storage.clear();
        if (!mounted) return;
        setState(() {
          _token = null;
          _role = null;
        });
        return;
      }
      await _storage.writeSession(
        token: token,
        role: role!,
        username: profile['username'] as String?,
        displayName: profile['display_name'] as String?,
      );
      if (!mounted) return;
      setState(() {
        _token = token;
        _role = role;
        _displayName = profile['display_name'] as String? ?? '';
      });
    } catch (_) {
      await _storage.clear();
      if (!mounted) return;
      setState(() {
        _token = null;
        _role = null;
      });
    }
  }

  Future<void> _logout() async {
    await _storage.clear();
    if (!mounted) return;
    setState(() {
      _token = null;
      _role = null;
      _displayName = '';
      _isPilotMode = false;
      _pilotAccount = null;
    });
  }

  void _exitPilotSession() {
    setState(() {
      _pilotAccount = null;
      _isPilotMode = true;
    });
  }

  @override
  void dispose() {
    _gateApi.close();
    _serverConfig.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sistem Identifikasi Kendaraan',
      debugShowCheckedModeBanner: false,
      theme: _buildAppTheme(Brightness.light),
      darkTheme: _buildAppTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: _showSplash
          ? AppSplashPage(onFinished: () {
              setState(() => _showSplash = false);
            })
          : _isCheckingSession
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : _isPilotMode
              ? _pilotAccount == null
                  ? PilotLoginPage(
                      onAuthenticated: (account) {
                        setState(() {
                          _pilotAccount = account;
                        });
                      },
                      onExit: _logout,
                    )
                  : _pilotAccount!.role == 'admin'
                      ? PilotAdminPage(
                          account: _pilotAccount!,
                          onLogout: _exitPilotSession,
                        )
                      : LprHomePage(
                          token: '',
                          onLogout: _exitPilotSession,
                          isPilotMode: true,
                          pilotOperatorUsername: _pilotAccount!.username,
                          pilotOperatorName: _pilotAccount!.displayName,
                        )
              : _token == null
                  ? LoginPage(
                      onAuthenticated: _authenticate,
                      onPilotMode: () {
                        setState(() => _isPilotMode = true);
                      },
                    )
                  : _role == 'registry_admin'
                      ? AdminHomePage(
                          token: _token!,
                          displayName: _displayName,
                          onLogout: _logout,
                        )
                      : LprHomePage(token: _token!, onLogout: _logout),
    );
  }
}

class DetectionBox {
  final double x1, y1, x2, y2;
  final int classId;
  final String label;
  final double confidence;
  String? plateText;

  DetectionBox({
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    required this.classId,
    required this.label,
    required this.confidence,
    this.plateText,
  });
}

class LprHomePage extends StatefulWidget {
  const LprHomePage({
    super.key,
    required this.token,
    required this.onLogout,
    this.isPilotMode = false,
    this.pilotOperatorUsername = 'petugas',
    this.pilotOperatorName = 'Petugas',
  });

  final String token;
  final VoidCallback onLogout;
  final bool isPilotMode;
  final String pilotOperatorUsername;
  final String pilotOperatorName;

  @override
  State<LprHomePage> createState() => _LprHomePageState();
}

class _LprHomePageState extends State<LprHomePage> {
  Interpreter? _interpreter;
  List<String> _labels = [];
  final TextRecognizer _textRecognizer =
      TextRecognizer(script: TextRecognitionScript.latin);
  final ImagePicker _picker = ImagePicker();
  final FaceDetectionService _faceDetectionService = FaceDetectionService();
  final PilotFaceTemplateStore _faceTemplates = PilotFaceTemplateStore();

  File? _imageFile;
  int _origWidth = 0;
  int _origHeight = 0;
  List<DetectionBox> _detections = [];
  bool _isModelReady = false;
  bool _isProcessing = false;
  bool _isProcessingFace = false;
  bool _isCheckingGate = false;
  bool _isSubmittingGateDecision = false;
  int _inferenceMs = 0;
  GateCheckResult? _gateResult;
  GateDecisionResult? _gateDecision;
  PilotVehicle? _pilotVehicle;
  String? _gateError;
  FaceDetectionResult? _faceResult;
  double? _pilotFaceSimilarity;
  String _pilotFaceStatus = 'not_checked';
  String? _manualReviewReason;
  final GateApi _gateApi = GateApi();
  String _statusMessage = 'Menyiapkan pemindai...';

  static const int inputSize = 640;
  static const double confThreshold = 0.45;
  static const double iouThreshold = 0.45;

  // FaceNet-512 cosine similarity threshold. DeepFace reports a cosine
  // distance of 0.30 for this model, which corresponds to ~0.70 similarity.
  // The preprocessing used here (prewhiten) differs from DeepFace's default,
  // so re-calibrate with genuine/impostor pairs before production use.
  static const double pilotFaceMatchThreshold = 0.70;
  bool get _plateMatches =>
      _gateResult?.registrationStatus == 'active';

  bool get _faceMatches {
    if (_isProcessingFace) return false;
    if (_faceResult?.isReady != true) return false;
    if (widget.isPilotMode) {
      return _faceResult?.embedding != null &&
          _pilotFaceStatus == 'match' &&
          PilotFaceMatchPolicy.isAutomaticMatch(
            modelValidated:
                FaceDetectionService.supportsAutomaticIdentityMatching,
            similarity: _pilotFaceSimilarity,
            threshold: pilotFaceMatchThreshold,
          );
    }
    // Normal mode trusts the backend recommendation, which uses the same
    // FaceNet-512 prewhiten pipeline, cosine similarity, and threshold.
    return _gateResult?.recommendation == 'allow';
  }

  bool get _canAllowAutomatically => _plateMatches && _faceMatches;

  bool get _canAllowGateDecision =>
      _gateResult != null &&
      !_isCheckingGate &&
      !_isProcessingFace &&
      !_isSubmittingGateDecision &&
      (_canAllowAutomatically ||
          (_manualReviewReason?.trim().isNotEmpty ?? false));

  @override
  void initState() {
    super.initState();
    _initModel();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness:
            isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      ),
    );
  }

  Future<void> _initModel() async {
    try {
      final options = InterpreterOptions()..threads = 4;
      _interpreter = await Interpreter.fromAsset(
        'assets/models/best.tflite',
        options: options,
      );

      final rawLabels =
          await rootBundle.loadString('assets/models/labels.txt');
      _labels = rawLabels
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      setState(() {
        _isModelReady = true;
        _statusMessage = 'Mesin Deteksi Siap';
      });
    } catch (e) {
      setState(() {
        _statusMessage = 'Gagal memuat model: $e';
      });
    }
  }

  Future<void> _pickAndDetect(ImageSource source) async {
    if (!_isModelReady ||
        _isProcessing ||
        _isProcessingFace ||
        _isSubmittingGateDecision) {
      return;
    }

    final XFile? picked = await _picker.pickImage(source: source);
    if (picked == null) return;

    setState(() {
      _isProcessing = true;
      _imageFile = File(picked.path);
      _detections = [];
      _gateResult = null;
      _gateDecision = null;
      _pilotVehicle = null;
      _gateError = null;
      _faceResult = null;
      _pilotFaceSimilarity = null;
      _pilotFaceStatus = 'not_checked';
      _manualReviewReason = null;
      _statusMessage = 'Menganalisis gambar...';
    });

    final stopwatch = Stopwatch()..start();

    try {
      final bytes = await _imageFile!.readAsBytes();
      final decodedImage = img.decodeImage(bytes);
      if (decodedImage == null) throw Exception('Gagal membaca file gambar.');

      _origWidth = decodedImage.width;
      _origHeight = decodedImage.height;

      // 1. Resize gambar ke 640x640
      final resized =
          img.copyResize(decodedImage, width: inputSize, height: inputSize);

      // 2. Susun input tensor format NCHW [1, 3, 640, 640]
      final inputBuffer = Float32List(1 * 3 * inputSize * inputSize);
      const int channelSize = inputSize * inputSize;
      for (int y = 0; y < inputSize; y++) {
        for (int x = 0; x < inputSize; x++) {
          final pixel = resized.getPixel(x, y);
          final idx = y * inputSize + x;
          inputBuffer[idx] = pixel.r / 255.0;
          inputBuffer[channelSize + idx] = pixel.g / 255.0;
          inputBuffer[2 * channelSize + idx] = pixel.b / 255.0;
        }
      }
      final input = inputBuffer.reshape([1, 3, inputSize, inputSize]);

      // 3. Siapkan output tensor [1, 7, 8400]
      final numChannels = 4 + _labels.length;
      const int numAnchors = 8400;
      final output = List.generate(
        1,
        (_) => List.generate(
          numChannels,
          (_) => List<double>.filled(numAnchors, 0.0),
        ),
      );

      // 4. Jalankan inferensi TFLite
      _interpreter!.run(input, output);

      // 5. Parsing kandidat deteksi
      final List<DetectionBox> candidates = [];
      final preds = output[0];

      for (int i = 0; i < numAnchors; i++) {
        double maxScore = 0.0;
        int bestClass = -1;

        for (int c = 0; c < _labels.length; c++) {
          final score = preds[4 + c][i];
          if (score > maxScore) {
            maxScore = score;
            bestClass = c;
          }
        }

        if (maxScore >= confThreshold && bestClass != -1) {
          double cx = preds[0][i];
          double cy = preds[1][i];
          double w = preds[2][i];
          double h = preds[3][i];

          if (w <= 1.0 && h <= 1.0) {
            cx *= inputSize;
            cy *= inputSize;
            w *= inputSize;
            h *= inputSize;
          }

          final double scaleX = _origWidth / inputSize;
          final double scaleY = _origHeight / inputSize;

          final double x1 =
              ((cx - w / 2) * scaleX).clamp(0.0, _origWidth.toDouble());
          final double y1 =
              ((cy - h / 2) * scaleY).clamp(0.0, _origHeight.toDouble());
          final double x2 =
              ((cx + w / 2) * scaleX).clamp(0.0, _origWidth.toDouble());
          final double y2 =
              ((cy + h / 2) * scaleY).clamp(0.0, _origHeight.toDouble());

          candidates.add(DetectionBox(
            x1: x1,
            y1: y1,
            x2: x2,
            y2: y2,
            classId: bestClass,
            label: _labels[bestClass],
            confidence: maxScore,
          ));
        }
      }

      // 6. Non-Maximum Suppression (NMS)
      final finalBoxes = _applyNMS(candidates, iouThreshold);

      // 7. Crop & OCR khusus untuk 'license_plate'
      final tempDir = Directory.systemTemp;
      int cropIdx = 0;

      for (final box in finalBoxes) {
        if (box.label == 'license_plate') {
          final boxW = box.x2 - box.x1;
          final boxH = box.y2 - box.y1;
          final padX = boxW * 0.08;
          final padY = boxH * 0.08;

          final cropX = math.max(0, (box.x1 - padX).round());
          final cropY = math.max(0, (box.y1 - padY).round());
          final cropW =
              math.min(_origWidth - cropX, (boxW + 2 * padX).round());
          final cropH =
              math.min(_origHeight - cropY, (boxH + 2 * padY).round());

          if (cropW > 5 && cropH > 5) {
            final cropped = img.copyCrop(
              decodedImage,
              x: cropX,
              y: cropY,
              width: cropW,
              height: cropH,
            );

            final cropFile =
                File('${tempDir.path}/plate_crop_${cropIdx++}.jpg');
            await cropFile.writeAsBytes(img.encodeJpg(cropped));

            final inputImage = InputImage.fromFile(cropFile);
            final recognizedText =
                await _textRecognizer.processImage(inputImage);

            box.plateText =
                extractPlateNumber(recognizedText.text) ?? 'TIDAK TERBACA';
          }
        }
      }

      stopwatch.stop();

      setState(() {
        _detections = finalBoxes;
        _inferenceMs = stopwatch.elapsedMilliseconds;
        _isProcessing = false;
        _statusMessage = 'Selesai (${_inferenceMs} ms)';
      });
    } catch (e) {
      stopwatch.stop();
      setState(() {
        _isProcessing = false;
        _statusMessage = 'Error: $e';
      });
    }
  }

  List<DetectionBox> _applyNMS(List<DetectionBox> boxes, double threshold) {
    boxes.sort((a, b) => b.confidence.compareTo(a.confidence));
    final List<DetectionBox> selected = [];
    final List<bool> suppressed = List.filled(boxes.length, false);

    for (int i = 0; i < boxes.length; i++) {
      if (suppressed[i]) continue;
      selected.add(boxes[i]);

      for (int j = i + 1; j < boxes.length; j++) {
        if (suppressed[j]) continue;
        if (boxes[i].classId == boxes[j].classId) {
          if (_calculateIoU(boxes[i], boxes[j]) > threshold) {
            suppressed[j] = true;
          }
        }
      }
    }
    return selected;
  }

  double _calculateIoU(DetectionBox a, DetectionBox b) {
    final interX1 = math.max(a.x1, b.x1);
    final interY1 = math.max(a.y1, b.y1);
    final interX2 = math.min(a.x2, b.x2);
    final interY2 = math.min(a.y2, b.y2);

    final interArea =
        math.max(0.0, interX2 - interX1) * math.max(0.0, interY2 - interY1);
    final areaA = (a.x2 - a.x1) * (a.y2 - a.y1);
    final areaB = (b.x2 - b.x1) * (b.y2 - b.y1);
    final unionArea = areaA + areaB - interArea;

    return unionArea <= 0 ? 0.0 : interArea / unionArea;
  }

  Future<void> _checkPlate(String plateText) async {
    if (_isProcessingFace || _isSubmittingGateDecision) {
      return;
    }
    setState(() {
      _isCheckingGate = true;
      _gateError = null;
      _gateResult = null;
      _gateDecision = null;
      _pilotVehicle = null;
      _faceResult = null;
      _pilotFaceSimilarity = null;
      _pilotFaceStatus = 'not_checked';
      _manualReviewReason = null;
    });

    final plateNumber = plateText == 'TIDAK TERBACA' ? null : plateText;
    try {
      if (widget.isPilotMode) {
        final lookup = plateNumber == null
            ? 'not_registered'
            : await PilotDatabase.instance.lookupPlate(plateNumber);
        final vehicle = plateNumber == null
            ? null
            : await PilotDatabase.instance.getVehicleByPlate(plateNumber);
        if (!mounted) return;
        final isRegistered = lookup == 'registered';
        setState(() {
          _pilotVehicle = vehicle;
          _gateResult = GateCheckResult(
            checkId: const Uuid().v4(),
            gateId: 'pilot-gate',
            plateNormalized: plateNumber,
            ocrConfidence: null,
            registrationStatus:
                isRegistered ? 'active' : lookup,
            faceMatchStatus:
                _faceResult?.isReady == true ? 'quality_ready' : 'quality_pending',
            overallStatus: isRegistered
                ? 'match'
                : lookup == 'not_registered'
                    ? 'not_registered'
                    : 'needs_review',
            decisionReason: isRegistered
                ? 'Kendaraan terdaftar dan memiliki otorisasi aktif'
                : lookup == 'not_registered'
                    ? 'Plat tidak terdaftar atau tidak aktif'
                    : 'Lookup memerlukan tinjauan petugas',
          );
          _isCheckingGate = false;
        });
        return;
      }

      final result = await _gateApi.createCheck(
        token: widget.token,
        plateNumber: plateNumber,
      );
      if (!mounted) return;
      setState(() {
        _gateResult = result;
        _isCheckingGate = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _gateError = error.message;
        _isCheckingGate = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _gateError = 'Tidak dapat terhubung ke server';
        _isCheckingGate = false;
      });
    }
  }

  Future<void> _compareFace() async {
    final embedding = _faceResult?.embedding;
    if (_faceResult?.isReady != true || embedding == null) {
      if (mounted) {
        setState(() {
          _pilotFaceSimilarity = null;
          _pilotFaceStatus = 'comparison_failed';
        });
      }
      return;
    }

    if (!widget.isPilotMode) {
      final check = _gateResult;
      if (check == null) {
        if (mounted) {
          setState(() {
            _pilotFaceSimilarity = null;
            _pilotFaceStatus = 'vehicle_unavailable';
          });
        }
        return;
      }

      setState(() {
        _pilotFaceSimilarity = null;
        _pilotFaceStatus = 'comparing';
      });
      try {
        final result = await _gateApi.matchFace(
          token: widget.token,
          checkId: check.checkId,
          embedding: embedding,
          modelVersion: FaceDetectionService.modelVersion,
          preprocessingVersion: FaceDetectionService.preprocessingVersion,
        );
        if (!mounted) return;
        setState(() {
          _gateResult = result;
          _pilotFaceSimilarity = result.faceSimilarity;
          _pilotFaceStatus = switch (result.faceMatchStatus) {
            'match' => 'match',
            'no_match' => 'mismatch',
            'no_template' => 'template_missing',
            'no_compatible_template' => 'model_mismatch',
            _ => 'comparison_failed',
          };
        });
      } on ApiException catch (error) {
        if (!mounted) return;
        setState(() {
          _pilotFaceSimilarity = null;
          _pilotFaceStatus = 'comparison_failed';
          _gateError = error.message;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _pilotFaceSimilarity = null;
          _pilotFaceStatus = 'comparison_failed';
          _gateError = 'Pencocokan wajah tidak dapat dihubungi ke server';
        });
      }
      return;
    }

    final vehicle = _pilotVehicle;
    if (vehicle == null) {
      if (mounted) {
        setState(() {
          _pilotFaceSimilarity = null;
          _pilotFaceStatus = 'vehicle_unavailable';
        });
      }
      return;
    }
    if (vehicle.status != 'active' || vehicle.ownerStatus != 'active') {
      if (mounted) {
        setState(() {
          _pilotFaceSimilarity = null;
          _pilotFaceStatus = 'vehicle_not_authorized';
        });
      }
      return;
    }

    List<double>? template;
    try {
      template = await _faceTemplates.read(vehicle.id);
    } catch (_) {
      if (mounted) {
        setState(() {
          _pilotFaceSimilarity = null;
          _pilotFaceStatus = 'comparison_failed';
        });
      }
      return;
    }
    if (!mounted) return;
    if (template == null) {
      setState(() {
        _pilotFaceSimilarity = null;
        _pilotFaceStatus = 'template_missing';
      });
      return;
    }

    var similarity = 0.0;
    try {
      similarity = PilotFaceSimilarity.cosine(embedding, template);
    } catch (_) {
      if (mounted) {
        setState(() {
          _pilotFaceSimilarity = null;
          _pilotFaceStatus = 'comparison_failed';
        });
      }
      return;
    }
    setState(() {
      _pilotFaceSimilarity = similarity;
      _pilotFaceStatus =
          similarity >= pilotFaceMatchThreshold ? 'match' : 'mismatch';
    });
  }

  Future<void> _captureFace(ImageSource source) async {
    if (_gateResult == null ||
        _isCheckingGate ||
        _isProcessing ||
        _isProcessingFace ||
        _isSubmittingGateDecision) {
      return;
    }

    setState(() => _isProcessingFace = true);
    try {
      final picked = await _picker.pickImage(
        source: source,
        preferredCameraDevice: CameraDevice.front,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 92,
      );
      if (picked == null) {
        if (mounted) setState(() => _isProcessingFace = false);
        return;
      }
      if (!mounted) return;

      setState(() {
        _faceResult = null;
        _pilotFaceSimilarity = null;
        _pilotFaceStatus = 'not_checked';
        _manualReviewReason = null;
      });

      final result = await _faceDetectionService.analyze(
        File(picked.path),
        generateEmbedding: true,
      );
      if (!mounted) return;

      setState(() => _faceResult = result);
      await _compareFace();
      if (mounted) setState(() => _isProcessingFace = false);
    } on PlatformException {
      _showFaceCaptureFailure();
    } on Exception {
      _showFaceCaptureFailure();
    }
  }

  void _showFaceCaptureFailure() {
    if (!mounted) return;
    setState(() {
      _isProcessingFace = false;
      _faceResult = const FaceDetectionResult(
        isReady: false,
        message: 'Foto wajah tidak dapat diproses',
        faceCount: 0,
      );
      _pilotFaceSimilarity = null;
      _pilotFaceStatus = 'comparison_failed';
      _manualReviewReason = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Foto wajah tidak dapat diproses. Periksa izin kamera atau galeri.',
        ),
      ),
    );
  }

  String _pilotFaceStatusMessage(String status) {
    return switch (status) {
      'comparing' => 'Membandingkan dengan template pemilik...',
      'template_missing' => 'Template wajah pemilik belum didaftarkan',
      'model_mismatch' => 'Template wajah memakai versi model yang berbeda',
      'owner_unlinked' => 'Kendaraan belum terhubung ke data pemilik',
      'vehicle_not_authorized' => 'Lookup tidak menunjukkan kendaraan aktif dan terdaftar',
      'vehicle_unavailable' => 'Kendaraan aktif tidak ditemukan untuk plat ini',
      'comparison_failed' => 'Perbandingan wajah gagal; perlu tinjauan petugas',
      'model_unverified' =>
        'Pencocokan otomatis ditangguhkan: model wajah belum tervalidasi. Gunakan Tinjau.',
      'match' => 'Wajah cocok dengan template pemilik',
      'mismatch' => 'Wajah tidak cocok dengan template pemilik',
      'not_checked' => 'Belum ada perbandingan FaceNet',
      _ => 'Perlu tinjauan petugas',
    };
  }

  Future<void> _recordGateDecision(String decision) async {
    if (_gateResult == null) return;
    if (decision == 'allow' && !_canAllowGateDecision) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Izinkan hanya tersedia setelah syarat cocok atau tinjauan manual',
          ),
        ),
      );
      return;
    }
    if (decision == 'allow' && _canAllowAutomatically) {
      await _submitGateDecision(decision, 'Plat dan wajah cocok otomatis');
      return;
    }
    if (decision == 'allow' &&
        (_manualReviewReason?.trim().isNotEmpty ?? false)) {
      await _submitGateDecision(decision, _manualReviewReason!.trim());
      return;
    }

    final reasonController = TextEditingController(
      text: _manualReviewReason ?? '',
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(decision == 'allow' ? 'Izinkan kendaraan' : 'Tinjau kendaraan'),
        content: TextField(
          controller: reasonController,
          maxLines: 3,
          maxLength: 500,
          decoration: const InputDecoration(
            labelText: 'Alasan keputusan',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      reasonController.dispose();
      return;
    }

    final reason = reasonController.text.trim();
    if (reason.isEmpty) {
      reasonController.dispose();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Alasan keputusan wajib diisi')),
      );
      return;
    }
    if (decision == 'allow' && !_canAllowGateDecision) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Izinkan hanya tersedia setelah syarat cocok atau tinjauan manual',
          ),
        ),
      );
      reasonController.dispose();
      return;
    }

    reasonController.dispose();
    await _submitGateDecision(decision, reason);
  }

  Future<void> _openGateReview() async {
    if (_gateResult == null ||
        _isCheckingGate ||
        _isProcessingFace ||
        _isSubmittingGateDecision) {
      return;
    }

    final reasonController = TextEditingController();
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tinjau hasil pemeriksaan'),
        content: TextField(
          controller: reasonController,
          maxLines: 3,
          maxLength: 500,
          decoration: const InputDecoration(
            labelText: 'Komentar petugas',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'refer'),
            child: const Text('Simpan Tinjau'),
          ),
          if (!_canAllowAutomatically)
            FilledButton(
              onPressed: () => Navigator.pop(context, 'override'),
              child: const Text('Komentar & Izinkan'),
            ),
        ],
      ),
    );
    final reason = reasonController.text.trim();
    reasonController.dispose();
    if (action == null) return;
    if (reason.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Komentar petugas wajib diisi')),
      );
      return;
    }

    if (action == 'override') {
      if (!mounted) return;
      setState(() => _manualReviewReason = reason);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Komentar tersimpan; Izinkan manual sekarang aktif'),
        ),
      );
      return;
    }

    await _submitGateDecision('refer', reason);
  }

  Future<void> _submitGateDecision(String decision, String reason) async {
    if (_gateResult == null || _isSubmittingGateDecision) return;
    if (decision == 'allow' && !_canAllowGateDecision) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Izinkan hanya tersedia setelah syarat cocok atau tinjauan manual'),
        ),
      );
      return;
    }

    setState(() => _isSubmittingGateDecision = true);
    try {
      if (widget.isPilotMode) {
        await PilotDatabase.instance.addGateCheck(PilotGateCheck(
          id: _gateResult!.checkId,
          plate: _gateResult!.plateNormalized,
          ocrConfidence: _gateResult!.ocrConfidence,
          faceQuality:
              _faceResult?.isReady == true ? 'layak' : 'tidak_layak',
          result: _gateResult!.overallStatus,
          reason: reason,
          decision: decision,
          createdAt: DateTime.now().toIso8601String(),
          operatorUsername: widget.pilotOperatorUsername,
          operatorName: widget.pilotOperatorName,
          faceMatchStatus: _pilotFaceStatus,
          faceSimilarity: _pilotFaceSimilarity,
        ));
        if (!mounted) return;
        setState(() {
          _gateDecision = GateDecisionResult(
            checkId: _gateResult!.checkId,
            decision: decision,
            reason: reason,
          );
          _gateError = null;
        });
        return;
      }

      final result = await _gateApi.recordDecision(
        token: widget.token,
        checkId: _gateResult!.checkId,
        decision: decision,
        reason: reason,
      );
      if (!mounted) return;
      setState(() {
        _gateDecision = result;
        _gateError = null;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _gateError = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _gateError = 'Keputusan tidak dapat dicatat ke server');
    } finally {
      if (mounted) {
        setState(() => _isSubmittingGateDecision = false);
      }
    }
  }

  String _gateResultLabel(String status) {
    switch (status) {
      case 'match':
        return 'Hasil plat: Terdaftar dan aktif';
      case 'no_match':
        return 'Hasil: Wajah tidak cocok';
      case 'not_registered':
        return 'Hasil: Tidak terdaftar';
      default:
        return 'Hasil: Perlu tinjauan petugas';
    }
  }

  void _copyPlate(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Nomor plat "$text" disalin ke clipboard'),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF0284C7),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  void dispose() {
    _interpreter?.close();
    _textRecognizer.close();
    _faceDetectionService.close();
    _gateApi.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final carCount = _detections.where((d) => d.classId == 0).length;
    final plateList = _detections.where((d) => d.classId == 1).toList();
    final vehicleDescription = [
      _pilotVehicle?.vehicleType ?? _gateResult?.vehicleType,
      _pilotVehicle?.vehicleModel ?? _gateResult?.vehicleModel,
    ]
        .whereType<String>()
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .join(' ');
    final ownerName =
        (_pilotVehicle?.ownerName ?? _gateResult?.ownerName)?.trim();
    final motoCount = _detections.where((d) => d.classId == 2).length;
    final statusColor = _statusMessage.startsWith('Error') ||
            _statusMessage.startsWith('Gagal')
        ? colorScheme.error
        : _isModelReady
            ? colorScheme.primary
            : colorScheme.tertiary;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const AppLogo(size: 38, compact: true),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Sistem Identifikasi Kendaraan',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              widget.isPilotMode
                                  ? 'Petugas · ${widget.pilotOperatorName}'
                                  : 'Petugas gerbang · Universitas Negeri Medan',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Keluar',
                        onPressed: widget.onLogout,
                        icon: const Icon(Icons.logout_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.circle, size: 8, color: statusColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _statusMessage,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_imageFile == null)
                      SizedBox(
                        height: MediaQuery.sizeOf(context).height - 240,
                        child: _buildReadyScreen(),
                      ),
                    if (_imageFile != null && !_isProcessing)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          children: [
                            _SummaryMetric(label: 'Mobil', count: carCount),
                            _SummaryDivider(color: colorScheme.outlineVariant),
                            _SummaryMetric(label: 'Motor', count: motoCount),
                            _SummaryDivider(color: colorScheme.outlineVariant),
                            _SummaryMetric(label: 'Plat', count: plateList.length),
                          ],
                        ),
                      ),
                    if (_imageFile != null)
                      SizedBox(
                        height: 290,
                        child: Container(
                          decoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: BorderRadius.circular(10),
                            border:
                                Border.all(color: colorScheme.outlineVariant),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              InteractiveViewer(
                                minScale: 1.0,
                                maxScale: 5.0,
                                child: Center(
                                  child: FittedBox(
                                    fit: BoxFit.contain,
                                    child: SizedBox(
                                      width: _origWidth.toDouble(),
                                      height: _origHeight.toDouble(),
                                      child: Stack(
                                        children: [
                                          Image.file(_imageFile!),
                                          CustomPaint(
                                            size: Size(
                                              _origWidth.toDouble(),
                                              _origHeight.toDouble(),
                                            ),
                                            painter: HudBoundingBoxPainter(
                                              _detections,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (_isProcessing)
                                Container(
                                  color:
                                      colorScheme.scrim.withOpacity(0.56),
                                  child: const Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        CircularProgressIndicator(
                                          color: Colors.white,
                                        ),
                                        SizedBox(height: 14),
                                        Text(
                                          'Mendeteksi objek dan membaca plat...',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (_imageFile != null &&
                        !_isProcessing &&
                        plateList.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          'Plat belum terdeteksi. Coba foto lain dengan plat terlihat jelas.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    if (plateList.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Text(
                            'Plat terdeteksi',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${plateList.length} hasil',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ...List.generate(plateList.length, (index) {
                        final detection = plateList[index];
                        final plateText = detection.plateText ?? '-';
                        final unreadable = plateText == 'TIDAK TERBACA';
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                          decoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: colorScheme.outlineVariant,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Plat ${index + 1} · OCR ${(detection.confidence * 100).toStringAsFixed(0)}%',
                                      style:
                                          theme.textTheme.labelSmall?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      plateText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Salin nomor plat',
                                onPressed: unreadable
                                    ? null
                                    : () => _copyPlate(plateText),
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.copy_outlined),
                              ),
                              const SizedBox(width: 4),
                              FilledButton.tonalIcon(
                                onPressed: _isCheckingGate || unreadable
                                    ? null
                                    : () => _checkPlate(plateText),
                                icon: const Icon(
                                  Icons.fact_check_outlined,
                                  size: 18,
                                ),
                                label: const Text('Periksa'),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],

                    if (_isCheckingGate)
                      const Padding(
                        padding: EdgeInsets.only(top: 14),
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                    if (_gateError != null)
                      Container(
                        margin: const EdgeInsets.only(top: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.error_outline_rounded,
                              color: colorScheme.onErrorContainer,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _gateError!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (_gateResult != null)
                      Container(
                        margin: const EdgeInsets.only(top: 16),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: colorScheme.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: colorScheme.outlineVariant),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  _gateResult!.overallStatus == 'match'
                                      ? Icons.check_circle_outline_rounded
                                      : Icons.info_outline_rounded,
                                  color: _gateResult!.overallStatus == 'match'
                                      ? colorScheme.primary
                                      : colorScheme.tertiary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _gateResultLabel(
                                          _gateResult!.overallStatus,
                                        ),
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        _gateResult!.decisionReason,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Divider(height: 1),
                            ),
                            _InspectionDetail(
                              icon: Icons.directions_car_outlined,
                              label: 'Kendaraan',
                              value: vehicleDescription.isEmpty
                                  ? 'Belum tersedia dari database'
                                  : vehicleDescription,
                            ),
                            const SizedBox(height: 10),
                            _InspectionDetail(
                              icon: Icons.person_outline_rounded,
                              label: 'Pemilik',
                              value: ownerName?.isNotEmpty == true
                                  ? ownerName!
                                  : 'Belum tersedia dari database',
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Icon(
                                  _faceResult?.isReady == true
                                      ? Icons.face_retouching_natural
                                      : Icons.face_outlined,
                                  size: 20,
                                  color: _faceResult?.isReady == true
                                      ? colorScheme.primary
                                      : colorScheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _faceResult == null
                                        ? 'Wajah belum dipindai'
                                        : '${_faceResult!.isReady ? 'Wajah siap' : 'Wajah belum siap'} · ${_faceResult!.message}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (_faceResult != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                _pilotFaceSimilarity == null
                                    ? _pilotFaceStatusMessage(
                                        _pilotFaceStatus,
                                      )
                                    : 'FaceNet ${_pilotFaceStatus == 'match' ? 'cocok' : 'tidak cocok'} · skor ${_pilotFaceSimilarity!.toStringAsFixed(3)} · ambang ${pilotFaceMatchThreshold.toStringAsFixed(2)}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                            if (_isProcessingFace) ...[
                              const SizedBox(height: 10),
                              const LinearProgressIndicator(minHeight: 2),
                            ],
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: _isCheckingGate ||
                                            _isProcessing ||
                                            _isProcessingFace ||
                                            _isSubmittingGateDecision
                                        ? null
                                        : () => _captureFace(ImageSource.camera),
                                    icon: _isProcessingFace
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.face_retouching_natural,
                                          ),
                                    label: Text(
                                      _isProcessingFace
                                          ? 'Memproses wajah...'
                                          : _faceResult == null
                                              ? 'Ambil foto wajah'
                                              : 'Ambil ulang wajah',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                IconButton(
                                  tooltip: 'Pilih foto dari galeri',
                                  onPressed: _isCheckingGate ||
                                          _isProcessing ||
                                          _isProcessingFace ||
                                          _isSubmittingGateDecision
                                      ? null
                                      : () => _captureFace(ImageSource.gallery),
                                  icon: const Icon(Icons.photo_library_outlined),
                                ),
                              ],
                            ),
                            if (_manualReviewReason != null) ...[
                              const SizedBox(height: 10),
                              Text(
                                'Komentar tinjauan: $_manualReviewReason',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.tertiary,
                                ),
                              ),
                            ],
                            const SizedBox(height: 14),
                            if (_gateDecision == null)
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: _isProcessingFace ||
                                              _isCheckingGate ||
                                              _isSubmittingGateDecision
                                          ? null
                                          : _openGateReview,
                                      icon: const Icon(
                                        Icons.rate_review_outlined,
                                      ),
                                      label: const Text('Tinjau'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: FilledButton.icon(
                                      onPressed: _canAllowGateDecision &&
                                              !_isCheckingGate &&
                                              !_isProcessingFace &&
                                              !_isSubmittingGateDecision
                                          ? () => _recordGateDecision('allow')
                                          : null,
                                      icon: _isSubmittingGateDecision
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Icon(Icons.check_rounded),
                                      label: Text(
                                        _isSubmittingGateDecision
                                            ? 'Menyimpan...'
                                            : 'Izinkan',
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            else
                              Text(
                                'Keputusan tersimpan: ${_gateDecision!.decision == 'allow' ? 'Izinkan' : 'Tinjau'} · ${_gateDecision!.reason}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.primary,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: colorScheme.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _isModelReady && !_isProcessing
                          ? () => _pickAndDetect(ImageSource.camera)
                          : null,
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('Ambil Foto'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isModelReady && !_isProcessing
                          ? () => _pickAndDetect(ImageSource.gallery)
                          : null,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Pilih Galeri'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReadyScreen() {
    final theme = Theme.of(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          'Siap Memindai Kendaraan',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Pastikan kondisi berikut sebelum mengambil gambar agar plat nomor terbaca akurat:',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 34),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            children: const [
              _CaptureGuideline(
                icon: Icons.center_focus_strong,
                title: 'Posisi Plat Terlihat Jelas',
                description:
                    'Ambil dari sudut depan atau belakang secara lurus.',
              ),
              SizedBox(height: 18),
              _CaptureGuideline(
                icon: Icons.wb_sunny_outlined,
                title: 'Pencahayaan Cukup',
                description:
                    'Hindari silau lampu langsung atau bayangan gelap.',
              ),
              SizedBox(height: 18),
              _CaptureGuideline(
                icon: Icons.straighten,
                title: 'Jarak Ideal (1,5 - 3 Meter)',
                description:
                    'Pastikan kendaraan dan plat masuk dalam bingkai foto.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CaptureGuideline extends StatelessWidget {
  const _CaptureGuideline({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 48,
          child: Icon(
            icon,
            size: 32,
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                description,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  final String label;
  final int count;

  const _SummaryMetric({
    required this.label,
    required this.count,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '$count',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryDivider extends StatelessWidget {
  final Color color;

  const _SummaryDivider({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 20,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      color: color,
    );
  }
}

class _InspectionDetail extends StatelessWidget {
  const _InspectionDetail({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 18,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 76,
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            style: theme.textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }
}

class HudBoundingBoxPainter extends CustomPainter {
  final List<DetectionBox> detections;

  HudBoundingBoxPainter(this.detections);

  Color _getColor(int classId) {
    switch (classId) {
      case 0:
        return const Color(0xFF38BDF8); // Cyan/Blue - cars
      case 1:
        return const Color(0xFF10B981); // Emerald - license_plate
      case 2:
        return const Color(0xFFFB923C); // Orange - motorcycle
      default:
        return Colors.redAccent;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = math.max(2.0, size.width / 500);
    final fontSize = math.max(12.0, size.width / 55);

    for (final box in detections) {
      final color = _getColor(box.classId);
      final rect = Rect.fromLTRB(box.x1, box.y1, box.x2, box.y2);
      final borderPaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth;
      canvas.drawRect(rect, borderPaint);

      final labelText = box.plateText != null
          ? '${box.plateText}'
          : '${box.label} ${(box.confidence * 100).toStringAsFixed(0)}%';

      final textPainter = TextPainter(
        text: TextSpan(
          text: labelText,
          style: TextStyle(
            color: Colors.white,
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            shadows: const [
              Shadow(color: Colors.black, blurRadius: 4),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '...',
      )..layout(maxWidth: math.max(0.0, size.width - box.x1));

      final textY = math.max(0.0, box.y1 - textPainter.height - 4);
      textPainter.paint(canvas, Offset(box.x1, textY));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}