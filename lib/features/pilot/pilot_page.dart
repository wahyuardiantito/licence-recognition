import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:platrecognition/features/face/face_capture_page.dart';
import 'package:platrecognition/features/face/face_detection_service.dart';
import 'package:platrecognition/features/pilot/pilot_database.dart';

class PilotPage extends StatefulWidget {
  const PilotPage({super.key, required this.onExit});

  final VoidCallback onExit;

  @override
  State<PilotPage> createState() => _PilotPageState();
}

class _PilotPageState extends State<PilotPage> {
  final _db = PilotDatabase.instance;
  final _plateController = TextEditingController();
  final _reasonController = TextEditingController();
  FaceDetectionResult? _faceResult;
  String? _lookupResult;
  List<PilotPerson> _persons = [];
  List<PilotVehicle> _vehicles = [];
  List<PilotAuthorization> _authorizations = [];
  List<PilotGateCheck> _checks = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _isLoading = true);
    final persons = await _db.getPersons();
    final vehicles = await _db.getVehicles();
    final authorizations = await _db.getAuthorizations();
    final checks = await _db.getGateChecks();
    if (!mounted) return;
    setState(() {
      _persons = persons;
      _vehicles = vehicles;
      _authorizations = authorizations;
      _checks = checks;
      _isLoading = false;
    });
  }

  Future<void> _lookup() async {
    final plate = _plateController.text.trim().toUpperCase();
    if (plate.isEmpty) {
      setState(() => _lookupResult = 'Nomor plat belum diisi');
      return;
    }
    final result = await _db.lookupPlate(plate);
    if (!mounted) return;
    setState(() {
      _lookupResult = switch (result) {
        'not_registered' => 'Plat tidak terdaftar atau tidak aktif',
        'registered' => 'Plat terdaftar dan memiliki otorisasi aktif',
        _ => 'Lookup memerlukan tinjauan petugas',
      };
    });
  }

  Future<void> _captureFace() async {
    final result = await Navigator.of(context).push<FaceDetectionResult>(
      MaterialPageRoute(builder: (_) => const FaceCapturePage()),
    );
    if (result != null && mounted) setState(() => _faceResult = result);
  }

  Future<void> _saveDecision(String decision) async {
    final reason = _reasonController.text.trim();
    if (reason.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Alasan keputusan wajib diisi')),
      );
      return;
    }

    await _db.addGateCheck(PilotGateCheck(
      id: const Uuid().v4(),
      plate: _plateController.text.trim().isEmpty
          ? null
          : _plateController.text.trim().toUpperCase(),
      ocrConfidence: null,
      faceQuality: _faceResult?.isReady == true ? 'layak' : 'tidak_layak',
      result: _lookupResult ?? 'needs_review',
      reason: reason,
      decision: decision,
      createdAt: DateTime.now().toIso8601String(),
    ));
    await _reload();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Keputusan pilot tersimpan lokal')),
    );
  }

  Future<void> _addPerson() async {
    final reference = TextEditingController();
    final name = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Tambah Orang Pilot'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: reference, decoration: const InputDecoration(labelText: 'Referensi sintetis')),
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama tampilan')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Tambah')),
        ],
      ),
    );
    if (confirmed != true) return;
    await _db.addPerson(const Uuid().v4(), reference.text.trim(), name.text.trim());
    await _reload();
  }

  Future<void> _addVehicle() async {
    final plate = TextEditingController();
    final type = TextEditingController(text: 'Mobil');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Tambah Kendaraan Pilot'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: plate, decoration: const InputDecoration(labelText: 'Nomor plat')),
            TextField(controller: type, decoration: const InputDecoration(labelText: 'Jenis kendaraan')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Tambah')),
        ],
      ),
    );
    if (confirmed != true) return;
    await _db.addVehicle(const Uuid().v4(), plate.text.trim().toUpperCase(), type.text.trim());
    await _reload();
  }

  Future<void> _addAuthorization() async {
    String? vehicleId;
    String? personId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Tambah Otorisasi Pilot'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: vehicleId,
                decoration: const InputDecoration(labelText: 'Kendaraan'),
                items: _vehicles.map((item) => DropdownMenuItem(value: item.id, child: Text(item.plate))).toList(),
                onChanged: (value) => setDialogState(() => vehicleId = value),
              ),
              DropdownButtonFormField<String>(
                value: personId,
                decoration: const InputDecoration(labelText: 'Orang'),
                items: _persons.map((item) => DropdownMenuItem(value: item.id, child: Text(item.name))).toList(),
                onChanged: (value) => setDialogState(() => personId = value),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Tambah')),
          ],
        ),
      ),
    );
    if (confirmed != true || vehicleId == null || personId == null) return;
    await _db.addAuthorization(const Uuid().v4(), vehicleId!, personId!);
    await _reload();
  }

  @override
  void dispose() {
    _plateController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Administrasi Pilot Lokal'),
          actions: [
            IconButton(
              tooltip: 'Muat ulang',
              onPressed: _reload,
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: 'Keluar pilot',
              onPressed: widget.onExit,
              icon: const Icon(Icons.logout_rounded),
            ),
          ],
          bottom: const TabBar(tabs: [
            Tab(icon: Icon(Icons.folder_shared_outlined), text: 'Registrasi'),
            Tab(icon: Icon(Icons.history_rounded), text: 'Log Lokal'),
          ]),
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(children: [
                _buildAdminTab(context),
                _buildLogTab(context),
              ]),
      ),
    );
  }

  Widget _buildCheckTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        TextField(
          controller: _plateController,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Nomor plat', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: FilledButton(onPressed: _lookup, child: const Text('Cek Lokal'))),
          const SizedBox(width: 12),
          Expanded(child: OutlinedButton(onPressed: _captureFace, child: const Text('Deteksi Wajah'))),
        ]),
        if (_lookupResult != null) ...[
          const SizedBox(height: 16),
          Text(_lookupResult!, style: Theme.of(context).textTheme.titleSmall),
        ],
        if (_faceResult != null) ...[
          const SizedBox(height: 8),
          Text(_faceResult!.message),
        ],
        const SizedBox(height: 16),
        TextField(
          controller: _reasonController,
          maxLines: 3,
          maxLength: 500,
          decoration: const InputDecoration(labelText: 'Alasan keputusan', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => _saveDecision('refer'), child: const Text('Tinjau'))),
          const SizedBox(width: 12),
          Expanded(child: FilledButton(onPressed: _faceResult?.isReady == true ? () => _saveDecision('allow') : null, child: const Text('Izinkan'))),
        ]),
      ],
    );
  }

  Widget _buildAdminTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.dataset_outlined)),
          title: const Text('Data sintetis'),
          subtitle: const Text('Reset ke data awal pilot offline'),
          trailing: IconButton(
            tooltip: 'Reset data pilot',
            onPressed: () async {
              await _db.resetPilotData();
              await _reload();
            },
            icon: const Icon(Icons.restart_alt_rounded),
          ),
          ),
        ),
        const SizedBox(height: 8),
        const Divider(),
        ListTile(title: const Text('Orang'), trailing: IconButton(onPressed: _addPerson, icon: const Icon(Icons.add_rounded))),
        ..._persons.map((item) => ListTile(
          title: Text(item.name),
          subtitle: Text('${item.reference} · ${item.status}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(onPressed: () async { await _db.setPersonStatus(item.id, item.status == 'active' ? 'inactive' : 'active'); await _reload(); }, icon: const Icon(Icons.swap_horiz_rounded)),
            IconButton(onPressed: () async { await _db.deletePerson(item.id); await _reload(); }, icon: const Icon(Icons.delete_outline_rounded)),
          ]),
        )),
        const Divider(),
        ListTile(title: const Text('Kendaraan'), trailing: IconButton(onPressed: _addVehicle, icon: const Icon(Icons.add_rounded))),
        ..._vehicles.map((item) => ListTile(
          title: Text(item.plate),
          subtitle: Text('${item.vehicleType} · ${item.status}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(onPressed: () async { await _db.setVehicleStatus(item.id, item.status == 'active' ? 'inactive' : 'active'); await _reload(); }, icon: const Icon(Icons.swap_horiz_rounded)),
            IconButton(onPressed: () async { await _db.deleteVehicle(item.id); await _reload(); }, icon: const Icon(Icons.delete_outline_rounded)),
          ]),
        )),
        const Divider(),
        ListTile(title: const Text('Otorisasi'), trailing: IconButton(onPressed: _addAuthorization, icon: const Icon(Icons.add_rounded))),
        ..._authorizations.map((item) => ListTile(
          title: Text('${item.personId} -> ${item.vehicleId}'),
          subtitle: Text(item.status),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(onPressed: () async { await _db.setAuthorizationStatus(item.id, item.status == 'active' ? 'inactive' : 'active'); await _reload(); }, icon: const Icon(Icons.swap_horiz_rounded)),
            IconButton(onPressed: () async { await _db.deleteAuthorization(item.id); await _reload(); }, icon: const Icon(Icons.delete_outline_rounded)),
          ]),
        )),
      ],
    );
  }

  Widget _buildLogTab(BuildContext context) {
    if (_checks.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.fact_check_outlined, size: 44),
              SizedBox(height: 12),
              Text('Belum ada keputusan pilot lokal'),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _checks.length,
      itemBuilder: (_, index) {
        final item = _checks[index];
        final allowed = item.decision == 'allow';
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: allowed
                  ? Theme.of(context).colorScheme.primaryContainer
                  : Theme.of(context).colorScheme.secondaryContainer,
              child: Icon(
                allowed ? Icons.check_circle_outline : Icons.manage_search,
              ),
            ),
            title: Text(item.plate ?? 'Plat tidak terbaca'),
            subtitle: Text(
              '${allowed ? 'Izinkan' : 'Tinjau'} · ${item.faceQuality}\n${item.reason}\n${item.createdAt}',
            ),
            isThreeLine: true,
          ),
        );
      },
    );
  }
}
