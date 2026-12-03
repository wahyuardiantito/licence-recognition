import 'dart:io';
import 'dart:isolate';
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

  _OcrLine({
    required this.text,
    required this.height,
    required this.top,
  });
}

class _PreprocessPayload {
  final Float32List tensorBuffer;
  final int origWidth;
  final int origHeight;
  final double scale;
  final double padX;
  final double padY;
  final String orientedJpgPath;

  _PreprocessPayload({
    required this.tensorBuffer,
    required this.origWidth,
    required this.origHeight,
    required this.scale,
    required this.padX,
    required this.padY,
    required this.orientedJpgPath,
  });
}

/// Dijalankan di background Isolate agar UI thread tidak macet/lag
_PreprocessPayload _preprocessImageInIsolate(
    String imagePath, String tempDirPath, int inputSize) {
  final bytes = File(imagePath).readAsBytesSync();
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw Exception('Gagal membaca file gambar.');
  }

  final oriented = img.bakeOrientation(decoded);
  final origW = oriented.width;
  final origH = oriented.height;

  // Simpan gambar terorientasi sekali saja untuk dipakai cropping plat
  final orientedPath = '$tempDirPath/lpr_oriented_src.jpg';
  File(orientedPath).writeAsBytesSync(img.encodeJpg(oriented, quality: 92));

  // Letterbox proporsional ke 640x640 dengan padding abu-abu (114)
  final scale = math.min(inputSize / origW, inputSize / origH);
  final newW = (origW * scale).round();
  final newH = (origH * scale).round();

  final resized = img.copyResize(
    oriented,
    width: newW,
    height: newH,
    interpolation: img.Interpolation.linear,
  );

  final canvas = img.Image(width: inputSize, height: inputSize);
  img.fill(canvas, color: img.ColorRgb8(114, 114, 114));

  final padX = ((inputSize - newW) / 2).floor();
  final padY = ((inputSize - newH) / 2).floor();
  img.compositeImage(canvas, resized, dstX: padX, dstY: padY);

  final tensorBuffer = Float32List(1 * 3 * inputSize * inputSize);
  const int channelSize = inputSize * inputSize;
  const double inv255 = 1.0 / 255.0;

  for (int y = 0; y < inputSize; y++) {
    final rowOffset = y * inputSize;
    for (int x = 0; x < inputSize; x++) {
      final pixel = canvas.getPixel(x, y);
      final idx = rowOffset + x;
      tensorBuffer[idx] = pixel.r * inv255;
      tensorBuffer[channelSize + idx] = pixel.g * inv255;
      tensorBuffer[2 * channelSize + idx] = pixel.b * inv255;
    }
  }

  return _PreprocessPayload(
    tensorBuffer: tensorBuffer,
    origWidth: origW,
    origHeight: origH,
    scale: scale,
    padX: padX.toDouble(),
    padY: padY.toDouble(),
    orientedJpgPath: orientedPath,
  );
}

/// Cropping & enhancement plat di background Isolate
List<String> _preparePlateCropsInIsolate(
  String orientedJpgPath,
  String tempDirPath,
  List<List<double>> plateCoords,
) {
  final bytes = File(orientedJpgPath).readAsBytesSync();
  final oriented = img.decodeImage(bytes);
  if (oriented == null) return [];

  final origW = oriented.width;
  final origH = oriented.height;
  final List<String> cropPaths = [];

  for (int i = 0; i < plateCoords.length; i++) {
    final c = plateCoords[i];
    final x1 = c[0];
    final y1 = c[1];
    final x2 = c[2];
    final y2 = c[3];

    final boxW = x2 - x1;
    final boxH = y2 - y1;

    final padX = boxW * 0.06;
    final padTop = boxH * 0.03;
    // Pangkas 20% bagian bawah (area bulan/tahun pajak) agar tidak mengganggu pembacaan
    final effectiveHeight = boxH * 0.80;

    final cropX = math.max(0, (x1 - padX).round());
    final cropY = math.max(0, (y1 - padTop).round());
    final cropW = math.min(origW - cropX, (boxW + 2 * padX).round());
    final cropH = math.min(origH - cropY, (effectiveHeight + padTop).round());

    if (cropW <= 10 || cropH <= 8) {
      cropPaths.add('');
      continue;
    }

    img.Image cropped = img.copyCrop(
      oriented,
      x: cropX,
      y: cropY,
      width: cropW,
      height: cropH,
    );

    // Upscale ringan & cepat (linear) jika plat kecil (< 400px)
    if (cropped.width < 400) {
      final scale = (400 / cropped.width).clamp(1.3, 2.5);
      cropped = img.copyResize(
        cropped,
        width: (cropped.width * scale).round(),
        height: (cropped.height * scale).round(),
        interpolation: img.Interpolation.linear,
      );
    }

    // Kontras ringan tanpa konvolusi berat yang merusak font
    cropped = img.adjustColor(cropped, contrast: 1.22);

    // Tambah bingkai tepi 14px agar karakter pertama & terakhir tidak menempel pinggir
    const int border = 14;
    final padded = img.Image(
      width: cropped.width + border * 2,
      height: cropped.height + border * 2,
    );
    img.fill(padded, color: img.ColorRgb8(230, 230, 230));
    img.compositeImage(padded, cropped, dstX: border, dstY: border);

    final outPath = '$tempDirPath/plate_crop_$i.jpg';
    File(outPath).writeAsBytesSync(img.encodeJpg(padded, quality: 92));
    cropPaths.add(outPath);
  }

  return cropPaths;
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
  static const double vehicleConfThreshold = 0.48;
  static const double plateConfThreshold = 0.42;
  static const double iouThreshold = 0.45;

  @override
  void initState() {
    super.initState();
    _initModel();
  }

  Future<void> _initModel() async {
    try {
      // Gunakan CPU multi-thread murni (tanpa NNAPI yang sering lambat kompilasi shader)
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
        _statusMessage = 'AI Engine Siap';
      });
    } catch (e) {
      setState(() {
        _statusMessage = 'Gagal memuat model: $e';
      });
    }
  }

  Future<void> _pickAndDetect(ImageSource source) async {
    if (!_isModelReady || _isProcessing) return;

    // Batasi maxWidth/maxHeight kamera/galeri ke 1600px agar decode & processing jauh lebih cepat
    final XFile? picked = await _picker.pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 92,
    );
    if (picked == null) return;

    setState(() {
      _isProcessing = true;
      _imageFile = File(picked.path);
      _detections = [];
      _statusMessage = 'Menganalisis gambar...';
    });

    final stopwatch = Stopwatch()..start();

    try {
      final tempDirPath = Directory.systemTemp.path;
      final imagePath = _imageFile!.path;

      // 1. Decode, orientasi, dan letterbox di background Isolate
      final prep = await Isolate.run(
        () => _preprocessImageInIsolate(imagePath, tempDirPath, inputSize),
      );

      _origWidth = prep.origWidth;
      _origHeight = prep.origHeight;

      // 2. Jalankan inferensi YOLOv8 TFLite
      final input = prep.tensorBuffer.reshape([1, 3, inputSize, inputSize]);
      final numChannels = 4 + _labels.length;
      const int numAnchors = 8400;
      final output = List.generate(
        1,
        (_) => List.generate(
          numChannels,
          (_) => List<double>.filled(numAnchors, 0.0),
        ),
      );

      _interpreter!.run(input, output);

      // 3. Parsing kandidat deteksi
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
        final threshold = (labelName == 'license_plate')
            ? plateConfThreshold
            : vehicleConfThreshold;

        if (maxScore >= threshold) {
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

          final double origCx = (cx - prep.padX) / prep.scale;
          final double origCy = (cy - prep.padY) / prep.scale;
          final double origW = w / prep.scale;
          final double origH = h / prep.scale;

          final double x1 =
              (origCx - origW / 2).clamp(0.0, _origWidth.toDouble());
          final double y1 =
              (origCy - origH / 2).clamp(0.0, _origHeight.toDouble());
          final double x2 =
              (origCx + origW / 2).clamp(0.0, _origWidth.toDouble());
          final double y2 =
              (origCy + origH / 2).clamp(0.0, _origHeight.toDouble());

          // Filter noise kotak yang terlalu kecil
          if ((x2 - x1) > 12 && (y2 - y1) > 8) {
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

      // 4. NMS per kelas + Cross-class NMS agar kotak ganda dengan kelas salah tidak menumpuk
      final classFiltered = _applyNMS(candidates, iouThreshold);
      final finalBoxes = _applyCrossClassNMS(classFiltered, 0.65);

      // 5. Siapkan crop plat di background Isolate
      final plateBoxes =
          finalBoxes.where((b) => b.label == 'license_plate').toList();

      if (plateBoxes.isNotEmpty) {
        final coords =
            plateBoxes.map((b) => [b.x1, b.y1, b.x2, b.y2]).toList();
        final orientedPath = prep.orientedJpgPath;

        final cropPaths = await Isolate.run(
          () => _preparePlateCropsInIsolate(orientedPath, tempDirPath, coords),
        );

        // 6. Jalankan ML Kit OCR sekali per plat
        for (int i = 0; i < plateBoxes.length; i++) {
          final path = cropPaths[i];
          if (path.isEmpty) {
            plateBoxes[i].plateText = 'TIDAK TERBACA';
            continue;
          }

          final cropFile = File(path);
          final decodedCrop = img.decodeImage(await cropFile.readAsBytes());
          final cropHeight = (decodedCrop?.height ?? 100).toDouble();

          final recognizedText = await _textRecognizer
              .processImage(InputImage.fromFile(cropFile));
          plateBoxes[i].plateText = _extractAndCleanIndonesianPlate(
            recognizedText,
            cropHeight,
          );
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

  String _extractAndCleanIndonesianPlate(
      RecognizedText recognizedText, double imageHeight) {
    final List<_OcrLine> validLines = [];

    for (final block in recognizedText.blocks) {
      for (final line in block.lines) {
        final box = line.boundingBox;

        // Abaikan teks kecil/tanggal di 22% bagian bawah potongan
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
          ));
        }
      }
    }

    if (validLines.isEmpty) return 'TIDAK TERBACA';

    final double maxHeight = validLines
        .map((e) => e.height)
        .reduce((a, b) => math.max<double>(a, b));

    final dominantLines =
        validLines.where((e) => e.height >= maxHeight * 0.55).toList();

    dominantLines.sort((a, b) => a.top.compareTo(b.top));

    for (final item in dominantLines) {
      final normalized = _normalizePlateStructure(item.text);
      if (normalized != null) return normalized;
    }

    final combined = dominantLines.map((e) => e.text).join(' ');
    final combinedNormalized = _normalizePlateStructure(combined);
    if (combinedNormalized != null) return combinedNormalized;

    // Buang baris berpola tanggal pajak (contoh: "08 28")
    final expiryRegex = RegExp(r'^\d{2}\s*\d{2}$');
    for (final item in dominantLines) {
      if (!expiryRegex.hasMatch(item.text)) return item.text;
    }

    return dominantLines.first.text;
  }

  String? _normalizePlateStructure(String raw) {
    final compact = raw.replaceAll(' ', '');
    if (compact.length < 3 || compact.length > 9) return null;

    // Cocokkan struktur: [1-2 huruf wilayah] [1-4 angka] [0-3 huruf seri]
    final match = RegExp(r'^([A-Z0-9]{1,2})(\d[0-9ODQILZSGB]{0,3})([A-Z0-9]{0,3})$')
        .firstMatch(compact);
    if (match == null) return null;

    final prefix = _fixLetters(match.group(1)!);
    final digits = _fixDigits(match.group(2)!);
    final suffix = _fixLetters(match.group(3)!);

    if (!RegExp(r'^[A-Z]{1,2}\d{1,4}[A-Z]{0,3}$')
        .hasMatch('$prefix$digits$suffix')) {
      return null;
    }

    return suffix.isEmpty ? '$prefix $digits' : '$prefix $digits $suffix';
  }

  String _fixLetters(String input) {
    return input
        .replaceAll('0', 'O')
        .replaceAll('1', 'I')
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

  /// Menghapus kotak tumpang-tindih beda kelas (misal mobil sekaligus terdeteksi motor di kotak sama)
  List<DetectionBox> _applyCrossClassNMS(
      List<DetectionBox> boxes, double threshold) {
    boxes.sort((a, b) => b.confidence.compareTo(a.confidence));
    final List<DetectionBox> selected = [];
    final List<bool> suppressed = List.filled(boxes.length, false);

    for (int i = 0; i < boxes.length; i++) {
      if (suppressed[i]) continue;
      selected.add(boxes[i]);

      for (int j = i + 1; j < boxes.length; j++) {
        if (suppressed[j]) continue;
        // Jangan saling menekan antara plat nomor dan kendaraan
        final isPlatePair = (boxes[i].label == 'license_plate') !=
            (boxes[j].label == 'license_plate');
        if (isPlatePair) continue;

        if (_calculateIoU(boxes[i], boxes[j]) > threshold) {
          suppressed[j] = true;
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