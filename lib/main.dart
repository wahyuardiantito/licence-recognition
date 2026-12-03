import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
  ));
  runApp(const LprApp());
}

class LprApp extends StatelessWidget {
  const LprApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'IndoLPR Vision',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0F172A),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF38BDF8),
          secondary: Color(0xFF818CF8),
          surface: Color(0xFF1E293B),
        ),
        useMaterial3: true,
      ),
      home: const LprHomePage(),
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

class _OcrLine {
  final String text;
  final double height;
  final double top;
  final double width;

  _OcrLine({
    required this.text,
    required this.height,
    required this.top,
    required this.width,
  });
}

class _LetterboxResult {
  final img.Image image;
  final double scale;
  final double padX;
  final double padY;

  _LetterboxResult({
    required this.image,
    required this.scale,
    required this.padX,
    required this.padY,
  });
}

class LprHomePage extends StatefulWidget {
  const LprHomePage({super.key});

  @override
  State<LprHomePage> createState() => _LprHomePageState();
}

class _LprHomePageState extends State<LprHomePage> {
  Interpreter? _interpreter;
  List<String> _labels = [];
  final TextRecognizer _textRecognizer =
      TextRecognizer(script: TextRecognitionScript.latin);
  final ImagePicker _picker = ImagePicker();

  File? _imageFile;
  int _origWidth = 0;
  int _origHeight = 0;
  List<DetectionBox> _detections = [];
  bool _isModelReady = false;
  bool _isProcessing = false;
  int _inferenceMs = 0;
  String _statusMessage = 'Menginisialisasi YOLOv8 Engine...';

  static const int inputSize = 640;
  static const double vehicleConfThreshold = 0.45;
  static const double plateConfThreshold = 0.28;
  static const double iouThreshold = 0.45;

  // Kode wilayah resmi plat nomor Indonesia untuk membantu koreksi karakter awal
  static const Set<String> _validRegionPrefixes = {
    'A', 'B', 'D', 'E', 'F', 'G', 'H', 'K', 'L', 'M', 'N', 'P', 'R', 'S', 'T', 'W', 'Z',
    'AA', 'AB', 'AD', 'AE', 'AG',
    'BA', 'BB', 'BD', 'BE', 'BG', 'BH', 'BK', 'BL', 'BM', 'BN', 'BP',
    'CC', 'CD',
    'DA', 'DB', 'DC', 'DD', 'DE', 'DG', 'DH', 'DK', 'DL', 'DM', 'DN', 'DP', 'DR', 'DT', 'DW',
    'EA', 'EB', 'ED',
    'KB', 'KH', 'KT', 'KU',
    'PA', 'PB', 'PG', 'PS', 'PT', 'PY',
    'RI',
  };

  @override
  void initState() {
    super.initState();
    _initModel();
  }

  Future<void> _initModel() async {
    try {
      final options = InterpreterOptions()..threads = 4;
      try {
        options.useNnApiForAndroid = true;
      } catch (_) {}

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
        _statusMessage = 'AI Engine Siap';
      });
    } catch (e) {
      setState(() {
        _statusMessage = 'Gagal memuat model: $e';
      });
    }
  }

  _LetterboxResult _applyLetterbox(img.Image src, int targetSize) {
    final srcW = src.width;
    final srcH = src.height;
    final scale = math.min(targetSize / srcW, targetSize / srcH);
    final newW = (srcW * scale).round();
    final newH = (srcH * scale).round();

    final resized = img.copyResize(
      src,
      width: newW,
      height: newH,
      interpolation: img.Interpolation.linear,
    );

    // Kanvas 640x640 dengan warna abu-abu standar YOLO (114, 114, 114)
    final canvas = img.Image(width: targetSize, height: targetSize);
    img.fill(canvas, color: img.ColorRgb8(114, 114, 114));

    final padX = ((targetSize - newW) / 2).floor();
    final padY = ((targetSize - newH) / 2).floor();

    img.compositeImage(canvas, resized, dstX: padX, dstY: padY);

    return _LetterboxResult(
      image: canvas,
      scale: scale,
      padX: padX.toDouble(),
      padY: padY.toDouble(),
    );
  }

  Future<void> _pickAndDetect(ImageSource source) async {
    if (!_isModelReady || _isProcessing) return;

    final XFile? picked = await _picker.pickImage(source: source);
    if (picked == null) return;

    setState(() {
      _isProcessing = true;
      _imageFile = File(picked.path);
      _detections = [];
      _statusMessage = 'Menganalisis gambar...';
    });

    final stopwatch = Stopwatch()..start();

    try {
      final bytes = await _imageFile!.readAsBytes();
      final decodedImage = img.decodeImage(bytes);
      if (decodedImage == null) throw Exception('Gagal membaca file gambar.');

      final orientedImage = img.bakeOrientation(decodedImage);

      _origWidth = orientedImage.width;
      _origHeight = orientedImage.height;

      // 1. Letterbox resize proporsional ke 640x640 agar plat tidak gepeng/distorsi
      final letterbox = _applyLetterbox(orientedImage, inputSize);
      final letterboxedImg = letterbox.image;

      // 2. Susun input tensor format NCHW [1, 3, 640, 640]
      final inputBuffer = Float32List(1 * 3 * inputSize * inputSize);
      const int channelSize = inputSize * inputSize;
      for (int y = 0; y < inputSize; y++) {
        for (int x = 0; x < inputSize; x++) {
          final pixel = letterboxedImg.getPixel(x, y);
          final idx = y * inputSize + x;
          inputBuffer[idx] = pixel.r / 255.0;
          inputBuffer[channelSize + idx] = pixel.g / 255.0;
          inputBuffer[2 * channelSize + idx] = pixel.b / 255.0;
        }
      }
      final input = inputBuffer.reshape([1, 3, inputSize, inputSize]);

      // 3. Siapkan output tensor [1, 4 + numClasses, 8400]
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

      // 5. Parsing kandidat deteksi dengan threshold khusus untuk plat nomor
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

        if (bestClass == -1) continue;

        final labelName = _labels[bestClass];
        final activeThreshold = (labelName == 'license_plate')
            ? plateConfThreshold
            : vehicleConfThreshold;

        if (maxScore >= activeThreshold) {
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

          // Kembalikan koordinat dari ruang letterbox 640x640 ke gambar asli
          final double origCx = (cx - letterbox.padX) / letterbox.scale;
          final double origCy = (cy - letterbox.padY) / letterbox.scale;
          final double origW = w / letterbox.scale;
          final double origH = h / letterbox.scale;

          final double x1 =
              (origCx - origW / 2).clamp(0.0, _origWidth.toDouble());
          final double y1 =
              (origCy - origH / 2).clamp(0.0, _origHeight.toDouble());
          final double x2 =
              (origCx + origW / 2).clamp(0.0, _origWidth.toDouble());
          final double y2 =
              (origCy + origH / 2).clamp(0.0, _origHeight.toDouble());

          if ((x2 - x1) > 4 && (y2 - y1) > 4) {
            candidates.add(DetectionBox(
              x1: x1,
              y1: y1,
              x2: x2,
              y2: y2,
              classId: bestClass,
              label: labelName,
              confidence: maxScore,
            ));
          }
        }
      }

      // 6. Non-Maximum Suppression (NMS)
      final finalBoxes = _applyNMS(candidates, iouThreshold);

      // 7. Smart Crop + Quiet Zone Padding + Dual-Pass Indonesian Plate OCR
      final tempDir = Directory.systemTemp;
      int cropIdx = 0;

      for (final box in finalBoxes) {
        if (box.label == 'license_plate') {
          final boxW = box.x2 - box.x1;
          final boxH = box.y2 - box.y1;

          // Beri margin kiri/kanan 8% dan atas 4% agar karakter tepi tidak terpotong
          final padX = boxW * 0.08;
          final padTop = boxH * 0.04;
          // Ambil 85% tinggi kotak (pangkas 15% paling bawah saja agar aman saat plat miring)
          final effectiveHeight = boxH * 0.85;

          final cropX = math.max(0, (box.x1 - padX).round());
          final cropY = math.max(0, (box.y1 - padTop).round());
          final cropW =
              math.min(_origWidth - cropX, (boxW + 2 * padX).round());
          final cropH = math.min(
              _origHeight - cropY, (effectiveHeight + padTop).round());

          if (cropW > 10 && cropH > 8) {
            img.Image cropped = img.copyCrop(
              orientedImage,
              x: cropX,
              y: cropY,
              width: cropW,
              height: cropH,
            );

            // Upscaling ke minimal lebar 520px untuk plat kecil/jauh
            if (cropped.width < 520) {
              final scale = (520 / cropped.width).clamp(1.5, 3.5);
              cropped = img.copyResize(
                cropped,
                width: (cropped.width * scale).round(),
                height: (cropped.height * scale).round(),
                interpolation: img.Interpolation.cubic,
              );
            }

            // Grayscale + peningkatan kontras & ketajaman karakter
            img.Image enhanced = img.grayscale(cropped);
            enhanced = img.adjustColor(enhanced, contrast: 1.32);
            enhanced = img.convolution(
              enhanced,
              filter: [0, -1, 0, -1, 5, -1, 0, -1, 0],
              div: 1,
            );

            // Tambahkan quiet-zone padding di sekeliling potongan agar ML Kit mudah mendeteksi tepi huruf
            final paddedNormal = _addQuietZonePadding(enhanced, 20, 235);

            final normalFile =
                File('${tempDir.path}/plate_crop_${cropIdx++}.jpg');
            await normalFile
                .writeAsBytes(img.encodeJpg(paddedNormal, quality: 95));

            final recognizedNormal = await _textRecognizer
                .processImage(InputImage.fromFile(normalFile));
            String result = _extractAndCleanIndonesianPlate(
              recognizedNormal,
              paddedNormal.height.toDouble(),
            );

            // Pass kedua (Auto-Invert): sangat membantu untuk plat hitam tulisan putih / bayangan gelap
            if (result == 'TIDAK TERBACA' || result.length < 4) {
              final inverted = img.invert(img.Image.from(enhanced));
              final paddedInverted = _addQuietZonePadding(inverted, 20, 235);
              final invFile =
                  File('${tempDir.path}/plate_crop_inv_${cropIdx++}.jpg');
              await invFile
                  .writeAsBytes(img.encodeJpg(paddedInverted, quality: 95));

              final recognizedInv = await _textRecognizer
                  .processImage(InputImage.fromFile(invFile));
              final invResult = _extractAndCleanIndonesianPlate(
                recognizedInv,
                paddedInverted.height.toDouble(),
              );

              if (invResult != 'TIDAK TERBACA' &&
                  (result == 'TIDAK TERBACA' ||
                      invResult.length > result.length)) {
                result = invResult;
              }
            }

            box.plateText = result;
          }
        }
      }

      stopwatch.stop();

      setState(() {
        _detections = finalBoxes;
        _inferenceMs = stopwatch.elapsedMilliseconds;
        _isProcessing = false;
        _statusMessage = 'Selesai ($_inferenceMs ms)';
      });
    } catch (e) {
      stopwatch.stop();
      setState(() {
        _isProcessing = false;
        _statusMessage = 'Error: $e';
      });
    }
  }

  img.Image _addQuietZonePadding(img.Image src, int border, int luminance) {
    final out = img.Image(
      width: src.width + border * 2,
      height: src.height + border * 2,
    );
    img.fill(out, color: img.ColorRgb8(luminance, luminance, luminance));
    img.compositeImage(out, src, dstX: border, dstY: border);
    return out;
  }

  String _extractAndCleanIndonesianPlate(
      RecognizedText recognizedText, double imageHeight) {
    final List<_OcrLine> validLines = [];

    for (final block in recognizedText.blocks) {
      for (final line in block.lines) {
        final box = line.boundingBox;

        // Buang teks yang berada di 22% area paling bawah (umumnya tanggal pajak/dudukan)
        if (box.top > imageHeight * 0.78) continue;

        final cleaned = line.text
            .toUpperCase()
            .replaceAll(RegExp(r'[^A-Z0-9 ]'), '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();

        if (cleaned.isNotEmpty) {
          validLines.add(_OcrLine(
            text: cleaned,
            height: box.height,
            top: box.top,
            width: box.width,
          ));
        }
      }
    }

    if (validLines.isEmpty) return 'TIDAK TERBACA';

    final double maxHeight = validLines
        .map((e) => e.height)
        .reduce((a, b) => math.max<double>(a, b));

    // Ambil hanya baris dengan tinggi huruf dominan (>= 52% dari baris terbesar)
    final dominantLines =
        validLines.where((e) => e.height >= maxHeight * 0.52).toList();

    dominantLines.sort((a, b) => a.top.compareTo(b.top));

    // 1. Cek per baris individual untuk pola plat lengkap
    for (final item in dominantLines) {
      final normalized = _normalizePlateStructure(item.text);
      if (normalized != null) return normalized;
    }

    // 2. Cek gabungan baris dominan (jika plat terpisah 2 baris/blok)
    final combined = dominantLines.map((e) => e.text).join(' ');
    final combinedNormalized = _normalizePlateStructure(combined);
    if (combinedNormalized != null) return combinedNormalized;

    // 3. Fallback parsial: pertahankan jika minimal terbaca angka plat (misal "1234 AB" atau "BK 1234")
    for (final item in dominantLines) {
      final partial = _normalizePartialPlate(item.text);
      if (partial != null) return partial;
    }

    final partialCombined = _normalizePartialPlate(combined);
    if (partialCombined != null) return partialCombined;

    // 4. Filter format tanggal berlaku (misal "08 28" atau "11 29")
    final expiryRegex = RegExp(r'^\d{2}\s*\d{2}$');
    for (final item in dominantLines) {
      if (!expiryRegex.hasMatch(item.text) && item.text.length >= 2) {
        return item.text;
      }
    }

    return dominantLines.first.text;
  }

  String? _normalizePlateStructure(String raw) {
    final tokens = raw.split(' ').where((t) => t.isNotEmpty).toList();

    // Coba parsing berbasis token spasi jika ML Kit sudah memisahkan 2-3 bagian
    if (tokens.length >= 2 && tokens.length <= 3) {
      final p1 = _fixRegionPrefix(tokens[0]);
      final p2 = _fixDigits(tokens[1]);
      final p3 = tokens.length == 3 ? _fixSuffixLetters(tokens[2]) : '';

      if (_validRegionPrefixes.contains(p1) &&
          RegExp(r'^\d{1,4}$').hasMatch(p2) &&
          RegExp(r'^[A-Z]{0,3}$').hasMatch(p3)) {
        return p3.isEmpty ? '$p1 $p2' : '$p1 $p2 $p3';
      }
    }

    // Fallback parsing karakter rapat tanpa spasi
    final compact = raw.replaceAll(' ', '');
    if (compact.length < 3 || compact.length > 9) return null;

    // Coba kecocokan 2-huruf kode wilayah terlebih dahulu (contoh: BK, BB, BL, BA, BM)
    for (final prefixLen in [2, 1]) {
      if (compact.length <= prefixLen + 1) continue;

      final rawPrefix = compact.substring(0, prefixLen);
      final fixedPrefix = _fixRegionPrefix(rawPrefix);
      if (!_validRegionPrefixes.contains(fixedPrefix)) continue;

      final rest = compact.substring(prefixLen);
      // Pisahkan 1-4 digit angka dan 0-3 huruf seri belakang
      for (int digitLen = math.min(4, rest.length); digitLen >= 1; digitLen--) {
        final rawDigits = rest.substring(0, digitLen);
        final rawSuffix = rest.substring(digitLen);
        if (rawSuffix.length > 3) continue;

        final fixedDigits = _fixDigits(rawDigits);
        final fixedSuffix = _fixSuffixLetters(rawSuffix);

        if (RegExp(r'^\d{1,4}$').hasMatch(fixedDigits) &&
            RegExp(r'^[A-Z]{0,3}$').hasMatch(fixedSuffix)) {
          return fixedSuffix.isEmpty
              ? '$fixedPrefix $fixedDigits'
              : '$fixedPrefix $fixedDigits $fixedSuffix';
        }
      }
    }

    return null;
  }

  String? _normalizePartialPlate(String raw) {
    final compact = raw.replaceAll(' ', '');
    if (compact.length < 3 || compact.length > 8) return null;

    // Pola angka + seri huruf (contoh: "1234 AB" saat kode wilayah depan silau)
    final numSuffixMatch = RegExp(r'^([0-9ODQILZSGB]{3,4})([A-Z0-9]{1,3})$')
        .firstMatch(compact);
    if (numSuffixMatch != null) {
      final digits = _fixDigits(numSuffixMatch.group(1)!);
      final suffix = _fixSuffixLetters(numSuffixMatch.group(2)!);
      if (RegExp(r'^\d{3,4}$').hasMatch(digits) &&
          RegExp(r'^[A-Z]{1,3}$').hasMatch(suffix)) {
        return '$digits $suffix';
      }
    }

    // Pola kode wilayah + angka saja (contoh: "BK 1234" saat seri belakang terpotong)
    for (final prefixLen in [2, 1]) {
      if (compact.length <= prefixLen + 2) continue;
      final prefix = _fixRegionPrefix(compact.substring(0, prefixLen));
      if (!_validRegionPrefixes.contains(prefix)) continue;

      final digits = _fixDigits(compact.substring(prefixLen));
      if (RegExp(r'^\d{3,4}$').hasMatch(digits)) {
        return '$prefix $digits';
      }
    }

    return null;
  }

  String _fixRegionPrefix(String input) {
    return input
        .replaceAll('0', 'D')
        .replaceAll('1', 'T')
        .replaceAll('2', 'Z')
        .replaceAll('4', 'A')
        .replaceAll('5', 'S')
        .replaceAll('6', 'G')
        .replaceAll('8', 'B');
  }

  String _fixSuffixLetters(String input) {
    return input
        .replaceAll('0', 'D')
        .replaceAll('1', 'T')
        .replaceAll('2', 'Z')
        .replaceAll('4', 'A')
        .replaceAll('5', 'S')
        .replaceAll('6', 'G')
        .replaceAll('8', 'B');
  }

  String _fixDigits(String input) {
    return input
        .replaceAll('O', '0')
        .replaceAll('D', '0')
        .replaceAll('Q', '0')
        .replaceAll('I', '1')
        .replaceAll('L', '1')
        .replaceAll('Z', '2')
        .replaceAll('S', '5')
        .replaceAll('G', '6')
        .replaceAll('B', '8');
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final carCount = _detections.where((d) => d.classId == 0).length;
    final plateList = _detections.where((d) => d.classId == 1).toList();
    final motoCount = _detections.where((d) => d.classId == 2).length;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // --- HEADER MODERN ---
            Container(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                border: Border(
                  bottom: BorderSide(color: Color(0xFF334155), width: 1),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF38BDF8).withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFF38BDF8).withOpacity(0.4),
                      ),
                    ),
                    child: const Icon(
                      Icons.document_scanner_rounded,
                      color: Color(0xFF38BDF8),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'IndoLPR Vision',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.4,
                          ),
                        ),
                        Text(
                          'YOLOv8n + Smart Plate OCR',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: _isModelReady
                          ? const Color(0xFF10B981).withOpacity(0.15)
                          : const Color(0xFFF59E0B).withOpacity(0.15),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: _isModelReady
                            ? const Color(0xFF10B981).withOpacity(0.5)
                            : const Color(0xFFF59E0B).withOpacity(0.5),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.circle,
                          size: 8,
                          color: _isModelReady
                              ? const Color(0xFF10B981)
                              : const Color(0xFFF59E0B),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _statusMessage,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: _isModelReady
                                ? const Color(0xFF34D399)
                                : const Color(0xFFFBBF24),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // --- RINGKASAN DETEKSI ---
            if (_imageFile != null && !_isProcessing)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    _StatChip(
                      icon: Icons.directions_car_filled_rounded,
                      label: 'Mobil',
                      count: carCount,
                      color: const Color(0xFF38BDF8),
                    ),
                    const SizedBox(width: 8),
                    _StatChip(
                      icon: Icons.two_wheeler_rounded,
                      label: 'Motor',
                      count: motoCount,
                      color: const Color(0xFFFB923C),
                    ),
                    const SizedBox(width: 8),
                    _StatChip(
                      icon: Icons.pin_rounded,
                      label: 'Plat',
                      count: plateList.length,
                      color: const Color(0xFF34D399),
                    ),
                  ],
                ),
              ),

            // --- KANVAS GAMBAR INTERAKTIF ---
            Expanded(
              child: Container(
                margin: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF334155), width: 1.5),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.35),
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_imageFile == null)
                      _buildEmptyPlaceholder()
                    else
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
                                    painter: HudBoundingBoxPainter(_detections),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_isProcessing)
                      Container(
                        color: const Color(0xFF0F172A).withOpacity(0.75),
                        child: const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircularProgressIndicator(
                                color: Color(0xFF38BDF8),
                              ),
                              SizedBox(height: 14),
                              Text(
                                'Mendeteksi Objek & Membaca Plat...',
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

            // --- HASIL PEMBACAAN PELAT NOMOR ---
            if (plateList.isNotEmpty)
              Container(
                height: 105,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: plateList.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, idx) {
                    final p = plateList[idx];
                    final plateStr = p.plateText ?? '-';
                    return Container(
                      width: 240,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: const Color(0xFF34D399).withOpacity(0.6),
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color:
                                      const Color(0xFF34D399).withOpacity(0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'PLAT #${idx + 1} • ${(p.confidence * 100).toStringAsFixed(0)}%',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF34D399),
                                  ),
                                ),
                              ),
                              InkWell(
                                onTap: () => _copyPlate(plateStr),
                                borderRadius: BorderRadius.circular(8),
                                child: const Padding(
                                  padding: EdgeInsets.all(4.0),
                                  child: Icon(
                                    Icons.copy_rounded,
                                    size: 16,
                                    color: Color(0xFF94A3B8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.black, width: 2),
                            ),
                            child: Text(
                              plateStr,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.black,
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 2.0,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),

            // --- TOMBOL AKSI BAWAH ---
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              child: Row(
                children: [
                  Expanded(
                    child: _GradientActionButton(
                      icon: Icons.camera_alt_rounded,
                      label: 'Ambil Foto',
                      colors: const [Color(0xFF0284C7), Color(0xFF2563EB)],
                      onTap: _isModelReady && !_isProcessing
                          ? () => _pickAndDetect(ImageSource.camera)
                          : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _GradientActionButton(
                      icon: Icons.photo_library_rounded,
                      label: 'Pilih Galeri',
                      colors: const [Color(0xFF4F46E5), Color(0xFF7C3AED)],
                      onTap: _isModelReady && !_isProcessing
                          ? () => _pickAndDetect(ImageSource.gallery)
                          : null,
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

  Widget _buildEmptyPlaceholder() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF38BDF8).withOpacity(0.08),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.add_a_photo_outlined,
            size: 48,
            color: Color(0xFF38BDF8),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Siap Memindai Kendaraan',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 6),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 40),
          child: Text(
            'Ambil foto dari kamera atau pilih gambar dari galeri untuk mendeteksi mobil, motor, dan nomor polisi.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: Color(0xFF94A3B8),
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}

class _StatChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final int count;
  final Color color;

  const _StatChip({
    required this.icon,
    required this.label,
    required this.count,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.35)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Text(
              '$count $label',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GradientActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final List<Color> colors;
  final VoidCallback? onTap;

  const _GradientActionButton({
    required this.icon,
    required this.label,
    required this.colors,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 15),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: disabled
                  ? [const Color(0xFF334155), const Color(0xFF334155)]
                  : colors,
            ),
            borderRadius: BorderRadius.circular(14),
            boxShadow: disabled
                ? []
                : [
                    BoxShadow(
                      color: colors.last.withOpacity(0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
      ),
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
    final strokeWidth = math.max(2.5, size.width / 240);
    final cornerLength = math.max(14.0, size.width / 35);
    final fontSize = math.max(14.0, size.width / 42);

    for (final box in detections) {
      final color = _getColor(box.classId);
      final rect = Rect.fromLTRB(box.x1, box.y1, box.x2, box.y2);

      final fillPaint = Paint()
        ..color = color.withOpacity(0.12)
        ..style = PaintingStyle.fill;
      canvas.drawRect(rect, fillPaint);

      final borderPaint = Paint()
        ..color = color.withOpacity(0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * 0.6;
      canvas.drawRect(rect, borderPaint);

      final cornerPaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * 1.6
        ..strokeCap = StrokeCap.round;

      final cLenX = math.min(cornerLength, rect.width / 3);
      final cLenY = math.min(cornerLength, rect.height / 3);

      canvas.drawLine(rect.topLeft, rect.topLeft + Offset(cLenX, 0), cornerPaint);
      canvas.drawLine(rect.topLeft, rect.topLeft + Offset(0, cLenY), cornerPaint);
      canvas.drawLine(rect.topRight, rect.topRight + Offset(-cLenX, 0), cornerPaint);
      canvas.drawLine(rect.topRight, rect.topRight + Offset(0, cLenY), cornerPaint);
      canvas.drawLine(rect.bottomLeft, rect.bottomLeft + Offset(cLenX, 0), cornerPaint);
      canvas.drawLine(rect.bottomLeft, rect.bottomLeft + Offset(0, -cLenY), cornerPaint);
      canvas.drawLine(rect.bottomRight, rect.bottomRight + Offset(-cLenX, 0), cornerPaint);
      canvas.drawLine(rect.bottomRight, rect.bottomRight + Offset(0, -cLenY), cornerPaint);

      final labelText = box.plateText != null
          ? '${box.plateText}'
          : '${box.label} ${(box.confidence * 100).toStringAsFixed(0)}%';

      final textPainter = TextPainter(
        text: TextSpan(
          text: labelText,
          style: TextStyle(
            color: Colors.black,
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final padH = fontSize * 0.5;
      final padV = fontSize * 0.25;
      final bgWidth = textPainter.width + padH * 2;
      final bgHeight = textPainter.height + padV * 2;
      final textY = math.max(0.0, box.y1 - bgHeight - 4);

      final labelBgRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(box.x1, textY, bgWidth, bgHeight),
        Radius.circular(fontSize * 0.35),
      );

      final labelBgPaint = Paint()..color = color;
      canvas.drawRRect(labelBgRect, labelBgPaint);
      textPainter.paint(canvas, Offset(box.x1 + padH, textY + padV));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
