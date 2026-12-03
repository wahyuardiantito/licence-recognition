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
  static const double confThreshold = 0.45;
  static const double iouThreshold = 0.45;

  @override
  void initState() {
    super.initState();
    _initModel();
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

      // Pastikan orientasi EXIF dari kamera HP diterapkan dengan benar
      final orientedImage = img.bakeOrientation(decodedImage);

      _origWidth = orientedImage.width;
      _origHeight = orientedImage.height;

      // 1. Resize gambar ke 640x640 untuk YOLOv8
      final resized =
          img.copyResize(orientedImage, width: inputSize, height: inputSize);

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

      // 7. Smart Crop + Image Enhancement + Indonesian Plate OCR
      final tempDir = Directory.systemTemp;
      int cropIdx = 0;

      for (final box in finalBoxes) {
        if (box.label == 'license_plate') {
          final boxW = box.x2 - box.x1;
          final boxH = box.y2 - box.y1;

          // BEST PRACTICE 1: Spatial Crop Proporsional Pelat Indonesia
          // Lebarkan sisi kiri & kanan 6% agar kode wilayah (misal 'BK') aman
          final padX = boxW * 0.06;
          // Tambah 2% di atas, dan pangkas 26% bagian bawah (area bulan/tahun & dudukan plat)
          final padTop = boxH * 0.02;
          final effectiveHeight = boxH * 0.74;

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

            // BEST PRACTICE 2: Upscaling & Peningkatan Kontras untuk OCR
            // Jika lebar potongan kecil (< 420px), perbesar agar karakter tajam
            if (cropped.width < 420) {
              final scale = (420 / cropped.width).clamp(1.5, 3.0);
              cropped = img.copyResize(
                cropped,
                width: (cropped.width * scale).round(),
                height: (cropped.height * scale).round(),
                interpolation: img.Interpolation.cubic,
              );
            }

            // Tingkatkan kontras ringan agar tepi karakter lebih tegas
            cropped = img.adjustColor(cropped, contrast: 1.25);

            final cropFile =
                File('${tempDir.path}/plate_crop_${cropIdx++}.jpg');
            await cropFile.writeAsBytes(img.encodeJpg(cropped, quality: 95));

            final inputImage = InputImage.fromFile(cropFile);
            final recognizedText =
                await _textRecognizer.processImage(inputImage);

            box.plateText = _extractAndCleanIndonesianPlate(
              recognizedText,
              cropped.height.toDouble(),
            );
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

  /// BEST PRACTICE 3 & 4: Penyaringan Spasial Baris + Koreksi Karakter Kontekstual
  String _extractAndCleanIndonesianPlate(
      RecognizedText recognizedText, double imageHeight) {
    final List> validLines = [];

    for (final block in recognizedText.blocks) {
      for (final line in block.lines) {
        final box = line.boundingBox;

        // Buang teks yang berada di 28% area paling bawah potongan gambar
        if (box.top > imageHeight * 0.72) continue;

        final cleaned = line.text
            .toUpperCase()
            .replaceAll(RegExp(r'[^A-Z0-9 ]'), '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();

        if (cleaned.isNotEmpty) {
          validLines.add({
            'text': cleaned,
            'height': box.height,
            'top': box.top,
          });
        }
      }
    }

    if (validLines.isEmpty) return 'TIDAK TERBACA';

    // Cari tinggi huruf terbesar untuk menyaring teks kecil (stiker/baut/dealer)
    final double maxHeight = validLines
        .map((e) => e['height'] as double)
        .reduce((a, b) => math.max(a, b));

    final dominantLines = validLines
        .where((e) => (e['height'] as double) >= maxHeight * 0.55)
        .toList();

    // Urutkan dari kiri/atas jika nomor terpecah menjadi beberapa blok sebaris
    dominantLines
        .sort((a, b) => (a['top'] as double).compareTo(b['top'] as double));

    // Coba evaluasi per baris dominan terlebih dahulu
    for (final item in dominantLines) {
      final normalized = _normalizePlateStructure(item['text'] as String);
      if (normalized != null) return normalized;
    }

    // Jika kode wilayah ("BK") dan angka ("1234 AB") terpisah jadi 2 blok, gabungkan lalu normalisasi
    final combined = dominantLines.map((e) => e['text'] as String).join(' ');
    final combinedNormalized = _normalizePlateStructure(combined);
    if (combinedNormalized != null) return combinedNormalized;

    // Fallback terakhir: kembalikan teks dominan pertama yang bukan pola masa berlaku (4 digit)
    final expiryRegex = RegExp(r'^\d{2}\s*\d{2}$');
    for (final item in dominantLines) {
      final t = item['text'] as String;
      if (!expiryRegex.hasMatch(t)) return t;
    }

    return dominantLines.first['text'] as String;
  }

  /// Memvalidasi dan mengoreksi kesalahan baca karakter berdasarkan posisi pelat Indonesia:
  /// Format: [1-2 Huruf Wilayah] [1-4 Angka Nomor] [0-3 Huruf Seri]
  String? _normalizePlateStructure(String raw) {
    final compact = raw.replaceAll(' ', '');
    if (compact.length < 3 || compact.length > 9) return null;

    // Pola fleksibel untuk menangkap 1-2 karakter awal, 1-4 karakter tengah, 0-3 karakter akhir
    final pattern = RegExp(r'^([A-Z0-9]{1,2}?)(\d[A-Z0-9]{0,3}?)([A-Z0-9]{0,3})$');
    final match = pattern.firstMatch(compact);
    if (match == null) return null;

    String prefix = _fixLetters(match.group(1) ?? '');
    String digits = _fixDigits(match.group(2) ?? '');
    String suffix = _fixLetters(match.group(3) ?? '');

    // Pastikan hasil akhir benar-benar mematuhi struktur baku pelat Indonesia
    final strictPlate = RegExp(r'^[A-Z]{1,2}\d{1,4}[A-Z]{0,3}$');
    final candidate = '$prefix$digits$suffix';

    if (!strictPlate.hasMatch(candidate)) return null;

    return suffix.isEmpty ? '$prefix $digits' : '$prefix $digits $suffix';
  }

  /// Mengubah angka yang sering salah dibaca OCR menjadi huruf pada posisi Kode Wilayah / Seri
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

  /// Mengubah huruf yang sering salah dibaca OCR menjadi angka pada posisi Nomor Urut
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