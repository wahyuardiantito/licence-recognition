import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:platrecognition/features/face/face_detection_service.dart';

class FaceCapturePage extends StatefulWidget {
  const FaceCapturePage({super.key, this.enableFaceNet = false});

  final bool enableFaceNet;

  @override
  State<FaceCapturePage> createState() => _FaceCapturePageState();
}

class _FaceCapturePageState extends State<FaceCapturePage> {
  final _picker = ImagePicker();
  final _service = FaceDetectionService();
  File? _image;
  FaceDetectionResult? _result;
  bool _isAnalyzing = false;

  Future<void> _pickAndAnalyze(ImageSource source) async {
    final picked = await _picker.pickImage(
      source: source,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 92,
    );
    if (picked == null) return;

    setState(() {
      _image = File(picked.path);
      _result = null;
      _isAnalyzing = true;
    });

    final result = await _service.analyze(
      _image!,
      generateEmbedding: widget.enableFaceNet,
    );
    if (!mounted) return;
    setState(() {
      _result = result;
      _isAnalyzing = false;
    });
  }

  @override
  void dispose() {
    _service.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Scaffold(
      appBar: AppBar(title: const Text('Deteksi Wajah')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Container(
                margin: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(8),
                ),
                clipBehavior: Clip.antiAlias,
                child: _image == null
                    ? const Center(child: Text('Ambil atau pilih foto wajah'))
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.file(_image!, fit: BoxFit.contain),
                          if (_isAnalyzing)
                            const ColoredBox(
                              color: Color(0x88000000),
                              child: Center(child: CircularProgressIndicator()),
                            ),
                        ],
                      ),
              ),
            ),
            if (result != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      result.isReady
                        ? widget.enableFaceNet
                          ? 'Embedding FaceNet siap'
                          : 'Wajah layak dideteksi'
                        : 'Wajah perlu diperbaiki',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text('${result.message} · Jumlah wajah: ${result.faceCount}'),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, result),
                      child: const Text('Gunakan hasil deteksi'),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _isAnalyzing
                          ? null
                          : () => _pickAndAnalyze(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('Kamera'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isAnalyzing
                          ? null
                          : () => _pickAndAnalyze(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Galeri'),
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
}
