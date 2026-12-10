import 'package:flutter/material.dart';

import 'package:platrecognition/features/admin/admin_api.dart';
import 'package:platrecognition/features/admin/admin_models.dart';
import 'package:platrecognition/features/face/face_capture_page.dart';
import 'package:platrecognition/features/face/face_detection_service.dart';
import 'package:platrecognition/features/gate/gate_api.dart';

/// Admin console in the app. All data comes from the same REST API used by
/// the web admin, so both surfaces stay in sync.
class AdminHomePage extends StatefulWidget {
  const AdminHomePage({
    super.key,
    required this.token,
    required this.displayName,
    required this.onLogout,
  });

  final String token;
  final String displayName;
  final VoidCallback onLogout;

  @override
  State<AdminHomePage> createState() => _AdminHomePageState();
}

class _AdminHomePageState extends State<AdminHomePage> {
  final _api = AdminApi();
  bool _isLoading = true;
  String? _error;
  StatsSummary _stats = const StatsSummary(
    persons: 0,
    vehicles: 0,
    operators: 0,
    templates: 0,
    checks: 0,
  );
  List<PersonRecord> _persons = [];
  List<VehicleRecord> _vehicles = [];
  List<OperatorRecord> _operators = [];
  List<CheckRecord> _checks = [];
  List<AuditRecord> _logs = [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final stats = await _api.getStats(widget.token);
      final persons = await _api.getPersons(widget.token);
      final vehicles = await _api.getVehicles(widget.token);
      final operators = await _api.getOperators(widget.token);
      final checks = await _api.getChecks(widget.token);
      final logs = await _api.getAuditLogs(widget.token);
      if (!mounted) return;
      setState(() {
        _stats = StatsSummary.fromJson(
          stats['stats'] as Map<String, dynamic>? ?? const {},
        );
        _persons = persons;
        _vehicles = vehicles;
        _operators = operators;
        _checks = checks;
        _logs = logs;
        _isLoading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Tidak dapat memuat data admin';
        _isLoading = false;
      });
    }
  }

  Future<void> _createPerson() async {
    final reference = TextEditingController();
    final name = TextEditingController();
    final plate = TextEditingController();
    final type = TextEditingController();
    final model = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tambah Pemilik'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: reference,
                decoration: const InputDecoration(labelText: 'Referensi kampus'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Nama lengkap'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: plate,
                decoration: const InputDecoration(
                  labelText: 'Nomor plat (opsional)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: type,
                decoration: const InputDecoration(
                  labelText: 'Jenis kendaraan (opsional)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: model,
                decoration: const InputDecoration(
                  labelText: 'Model kendaraan (opsional)',
                ),
              ),
            ],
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
    if (created != true) return;
    String? optional(TextEditingController controller) {
      final value = controller.text.trim();
      return value.isEmpty ? null : value;
    }

    // One atomic call: the owner and (optional) vehicle save together.
    await _run(() => _api.createRegistration(
          widget.token,
          campusReference: reference.text.trim(),
          displayName: name.text.trim(),
          plateNumber: optional(plate),
          vehicleType: optional(type),
          vehicleModel: optional(model),
        ));
  }

  Future<void> _createVehicle() async {
    if (_persons.isEmpty) {
      _showMessage('Tambahkan pemilik terlebih dahulu');
      return;
    }
    final plate = TextEditingController();
    final type = TextEditingController();
    String ownerId = _persons.first.id;
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Tambah Kendaraan'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: plate,
                decoration: const InputDecoration(labelText: 'Nomor plat'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: ownerId,
                decoration: const InputDecoration(labelText: 'Pemilik'),
                items: _persons
                    .map((person) => DropdownMenuItem(
                          value: person.id,
                          child: Text(person.displayName),
                        ))
                    .toList(),
                onChanged: (value) =>
                    setDialogState(() => ownerId = value ?? ownerId),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: type,
                decoration: const InputDecoration(labelText: 'Jenis (opsional)'),
              ),
            ],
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
      ),
    );
    if (created != true) return;
    await _run(() => _api.createVehicle(
          widget.token,
          plateNumber: plate.text.trim(),
          ownerId: ownerId,
          vehicleType: type.text.trim().isEmpty ? null : type.text.trim(),
        ));
  }

  Future<void> _createOperator() async {
    final username = TextEditingController();
    final password = TextEditingController();
    final name = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tambah Petugas'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: username,
              decoration: const InputDecoration(labelText: 'Username'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Nama tampilan'),
            ),
          ],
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
    if (created != true) return;
    await _run(() => _api.createOperator(
          widget.token,
          username: username.text.trim(),
          password: password.text,
          displayName: name.text.trim(),
        ));
  }

  Future<void> _enrollFace(PersonRecord person) async {
    final consent = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Persetujuan pemilik'),
        content: Text(
          'Pastikan ${person.displayName} menyetujui pengambilan template wajah. '
          'Foto tidak dikirim atau disimpan; hanya vektor wajah yang dikirim.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Setuju, lanjut'),
          ),
        ],
      ),
    );
    if (consent != true || !mounted) return;

    final result = await Navigator.push<FaceDetectionResult>(
      context,
      MaterialPageRoute(
        builder: (_) => const FaceCapturePage(enableFaceNet: true),
      ),
    );
    final embedding = result?.embedding;
    if (result?.isReady != true || embedding == null) return;

    await _run(() => _api.createFaceTemplate(
          widget.token,
          personId: person.id,
          embedding: embedding,
          modelVersion: FaceDetectionService.modelVersion,
          preprocessingVersion: FaceDetectionService.preprocessingVersion,
        ));
    if (mounted) _showMessage('Template wajah tersimpan');
  }

  Future<void> _openPersonDetail(PersonRecord person) async {
    PersonDetail detail;
    try {
      detail = await _api.getPerson(widget.token, person.id);
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message);
      return;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(detail.person.displayName),
              subtitle: Text(
                '${detail.person.campusReference} · ${detail.person.status}',
              ),
              trailing: FilledButton.tonal(
                onPressed: () {
                  Navigator.pop(context);
                  _editRegistration(detail);
                },
                child: const Text('Ubah'),
              ),
            ),
            const Divider(height: 1),
            if (detail.vehicles.isEmpty)
              const ListTile(title: Text('Belum ada kendaraan')),
            for (final vehicle in detail.vehicles)
              ListTile(
                leading: const Icon(Icons.directions_car),
                title: Text(vehicle.plateNumber),
                subtitle: Text(
                  '${vehicle.vehicleType ?? 'tanpa jenis'} · '
                  '${vehicle.registrationStatus}',
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _editRegistration(PersonDetail detail) async {
    final reference = TextEditingController(text: detail.person.campusReference);
    final name = TextEditingController(text: detail.person.displayName);
    String status = detail.person.status;
    String? vehicleId;
    final plate = TextEditingController();
    final type = TextEditingController();
    final model = TextEditingController();

    void loadVehicle(VehicleRecord? vehicle) {
      vehicleId = vehicle?.id;
      plate.text = vehicle?.plateNumber ?? '';
      type.text = vehicle?.vehicleType ?? '';
      model.text = vehicle?.vehicleModel ?? '';
    }

    // Start on the first vehicle so "Ubah" edits an existing row by default.
    if (detail.vehicles.isNotEmpty) loadVehicle(detail.vehicles.first);

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Ubah Pemilik'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: reference,
                  decoration: const InputDecoration(
                    labelText: 'Referensi kampus',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Nama lengkap'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: status,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: const [
                    DropdownMenuItem(value: 'active', child: Text('Aktif')),
                    DropdownMenuItem(value: 'inactive', child: Text('Nonaktif')),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => status = value ?? status),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: vehicleId ?? '',
                  decoration: const InputDecoration(
                    labelText: 'Kendaraan',
                    helperText: 'Pilih "Kendaraan baru" untuk menambah',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Kendaraan baru (isi plat di bawah)'),
                    ),
                    for (final vehicle in detail.vehicles)
                      DropdownMenuItem(
                        value: vehicle.id,
                        child: Text(vehicle.plateNumber),
                      ),
                  ],
                  onChanged: (value) => setDialogState(() {
                    VehicleRecord? selected;
                    for (final vehicle in detail.vehicles) {
                      if (vehicle.id == value) selected = vehicle;
                    }
                    loadVehicle(selected);
                    vehicleId = selected?.id;
                  }),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: plate,
                  decoration: const InputDecoration(
                    labelText: 'Nomor plat',
                    hintText: 'Kosongkan bila tidak menambah kendaraan',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: type,
                  decoration: const InputDecoration(
                    labelText: 'Jenis kendaraan (opsional)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: model,
                  decoration: const InputDecoration(
                    labelText: 'Model kendaraan (opsional)',
                  ),
                ),
              ],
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
      ),
    );
    if (saved != true) return;

    String? optional(String value) {
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    final changes = <String, dynamic>{
      'campus_reference': reference.text.trim(),
      'display_name': name.text.trim(),
      'status': status,
    };
    final plateNumber = optional(plate.text);
    if (vehicleId != null) {
      changes['vehicle_id'] = vehicleId;
      // Send vehicle fields even when blank so the owner can clear them.
      changes['vehicle_type'] = optional(type.text);
      changes['vehicle_model'] = optional(model.text);
      if (plateNumber != null) changes['plate_number'] = plateNumber;
    } else if (plateNumber != null) {
      changes['plate_number'] = plateNumber;
      changes['vehicle_type'] = optional(type.text);
      changes['vehicle_model'] = optional(model.text);
    }

    await _run(
      () => _api.updateRegistration(widget.token, detail.person.id, changes),
    );
  }

  Future<void> _showTemplates(PersonRecord person) async {
    List<FaceTemplateRecord> templates;
    try {
      templates = await _api.getFaceTemplates(widget.token, person.id);
    } on ApiException catch (error) {
      _showMessage(error.message);
      return;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text('Template wajah · ${person.displayName}'),
              subtitle: Text('${templates.length} template'),
            ),
            if (templates.isEmpty)
              const ListTile(title: Text('Belum ada template')),
            for (final template in templates)
              ListTile(
                title: Text(template.modelVersion),
                subtitle: Text(
                  '${template.preprocessingVersion} · '
                  '${template.isActive ? 'aktif' : 'nonaktif'}',
                ),
                trailing: template.isActive
                    ? TextButton(
                        onPressed: () async {
                          Navigator.pop(context);
                          await _run(() => _api.deactivateFaceTemplate(
                                widget.token,
                                personId: person.id,
                                templateId: template.id,
                              ));
                        },
                        child: const Text('Nonaktifkan'),
                      )
                    : null,
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      await _reload();
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message);
    } catch (_) {
      if (mounted) _showMessage('Operasi gagal');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: AppBar(
          title: Text('Admin · ${widget.displayName}'),
          actions: [
            IconButton(
              tooltip: 'Muat ulang',
              onPressed: _isLoading ? null : _reload,
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: 'Keluar',
              onPressed: widget.onLogout,
              icon: const Icon(Icons.logout_rounded),
            ),
          ],
          bottom: const TabBar(isScrollable: true, tabs: [
            Tab(text: 'Ringkasan'),
            Tab(text: 'Pemilik'),
            Tab(text: 'Kendaraan'),
            Tab(text: 'Petugas'),
            Tab(text: 'Pemeriksaan'),
            Tab(text: 'Log'),
          ]),
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center),
                    ),
                  )
                : TabBarView(children: [
                    _SummaryTab(stats: _stats, checks: _checks),
                    _PersonsTab(
                      persons: _persons,
                      onDetail: _openPersonDetail,
                      onEnroll: _enrollFace,
                      onTemplates: _showTemplates,
                      onDeactivate: (person) => _run(
                        () => _api.updatePerson(
                          widget.token,
                          person.id,
                          {'status': 'inactive'},
                        ),
                      ),
                    ),
                    _VehiclesTab(
                      vehicles: _vehicles,
                      onDeactivate: (vehicle) => _run(
                        () => _api.updateVehicle(
                          widget.token,
                          vehicle.id,
                          {'registration_status': 'inactive'},
                        ),
                      ),
                    ),
                    _OperatorsTab(
                      operators: _operators,
                      onToggle: (operator) => _run(
                        () => _api.setOperatorStatus(
                          widget.token,
                          id: operator.id,
                          isActive: !operator.isActive,
                        ),
                      ),
                    ),
                    _ChecksTab(checks: _checks),
                    _AuditTab(logs: _logs),
                  ]),
        floatingActionButton: Builder(
          builder: (context) {
            final controller = DefaultTabController.of(context);
            return AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                final index = controller.index;
                if (index == 0 || index == 4 || index == 5) {
                  return const SizedBox.shrink();
                }
                return FloatingActionButton(
                  onPressed: index == 1
                      ? _createPerson
                      : index == 2
                          ? _createVehicle
                          : _createOperator,
                  tooltip: 'Tambah',
                  child: const Icon(Icons.add_rounded),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _SummaryTab extends StatelessWidget {
  const _SummaryTab({required this.stats, required this.checks});

  final StatsSummary stats;
  final List<CheckRecord> checks;

  @override
  Widget build(BuildContext context) {
    final cards = [
      ('Pemilik', stats.persons, Icons.people_outline_rounded),
      ('Kendaraan', stats.vehicles, Icons.directions_car_outlined),
      ('Petugas aktif', stats.operators, Icons.badge_outlined),
      ('Template aktif', stats.templates, Icons.face_outlined),
      ('Pemeriksaan', stats.checks, Icons.fact_check_outlined),
    ];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [for (final card in cards) _StatCard(card)],
        ),
        const SizedBox(height: 20),
        Text('Pemeriksaan terbaru', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        _ChecksList(checks: checks.take(10).toList()),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard(this.data);

  final (String, int, IconData) data;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 160,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(data.$3),
              const SizedBox(height: 12),
              Text('${data.$2}', style: Theme.of(context).textTheme.headlineSmall),
              Text(data.$1),
            ],
          ),
        ),
      ),
    );
  }
}

class _PersonsTab extends StatelessWidget {
  const _PersonsTab({
    required this.persons,
    required this.onDetail,
    required this.onEnroll,
    required this.onTemplates,
    required this.onDeactivate,
  });

  final List<PersonRecord> persons;
  final Future<void> Function(PersonRecord) onDetail;
  final Future<void> Function(PersonRecord) onEnroll;
  final Future<void> Function(PersonRecord) onTemplates;
  final Future<void> Function(PersonRecord) onDeactivate;

  @override
  Widget build(BuildContext context) {
    if (persons.isEmpty) return const Center(child: Text('Belum ada pemilik'));
    return ListView.builder(
      itemCount: persons.length,
      itemBuilder: (context, index) {
        final person = persons[index];
        return ListTile(
          title: Text(person.displayName),
          subtitle: Text('${person.campusReference} · ${person.status}'),
          onTap: () => onDetail(person),
          trailing: PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'detail') onDetail(person);
              if (value == 'enroll') onEnroll(person);
              if (value == 'templates') onTemplates(person);
              if (value == 'deactivate') onDeactivate(person);
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'detail', child: Text('Detail & ubah')),
              PopupMenuItem(value: 'enroll', child: Text('Daftarkan wajah')),
              PopupMenuItem(value: 'templates', child: Text('Lihat template')),
              PopupMenuItem(value: 'deactivate', child: Text('Nonaktifkan')),
            ],
          ),
        );
      },
    );
  }
}

class _VehiclesTab extends StatelessWidget {
  const _VehiclesTab({required this.vehicles, required this.onDeactivate});

  final List<VehicleRecord> vehicles;
  final Future<void> Function(VehicleRecord) onDeactivate;

  @override
  Widget build(BuildContext context) {
    if (vehicles.isEmpty) return const Center(child: Text('Belum ada kendaraan'));
    return ListView.builder(
      itemCount: vehicles.length,
      itemBuilder: (context, index) {
        final vehicle = vehicles[index];
        return ListTile(
          title: Text(vehicle.plateNumber),
          subtitle: Text(
            '${vehicle.ownerName ?? '-'} · '
            '${vehicle.vehicleType ?? 'tanpa jenis'} · '
            '${vehicle.registrationStatus}',
          ),
          trailing: vehicle.registrationStatus == 'active'
              ? IconButton(
                  tooltip: 'Nonaktifkan',
                  onPressed: () => onDeactivate(vehicle),
                  icon: const Icon(Icons.block_rounded),
                )
              : null,
        );
      },
    );
  }
}

class _OperatorsTab extends StatelessWidget {
  const _OperatorsTab({required this.operators, required this.onToggle});

  final List<OperatorRecord> operators;
  final Future<void> Function(OperatorRecord) onToggle;

  @override
  Widget build(BuildContext context) {
    if (operators.isEmpty) return const Center(child: Text('Belum ada petugas'));
    return ListView.builder(
      itemCount: operators.length,
      itemBuilder: (context, index) {
        final operator = operators[index];
        return SwitchListTile(
          title: Text(operator.displayName),
          subtitle: Text(
            '${operator.username} · ${operator.isActive ? 'aktif' : 'nonaktif'}',
          ),
          value: operator.isActive,
          onChanged: (_) => onToggle(operator),
        );
      },
    );
  }
}

class _ChecksTab extends StatelessWidget {
  const _ChecksTab({required this.checks});

  final List<CheckRecord> checks;

  @override
  Widget build(BuildContext context) => _ChecksList(checks: checks);
}

class _ChecksList extends StatelessWidget {
  const _ChecksList({required this.checks});

  final List<CheckRecord> checks;

  @override
  Widget build(BuildContext context) {
    if (checks.isEmpty) return const Center(child: Text('Belum ada pemeriksaan'));
    return ListView.builder(
      shrinkWrap: true,
      physics: const ClampingScrollPhysics(),
      itemCount: checks.length,
      itemBuilder: (context, index) {
        final check = checks[index];
        final score = check.faceSimilarity;
        return ListTile(
          title: Text(check.plateNormalized),
          subtitle: Text(
            '${check.ownerName ?? '-'} · ${check.recommendation} · '
            '${check.decision ?? 'belum diputuskan'}',
          ),
          trailing: Text(score == null ? '-' : score.toStringAsFixed(3)),
        );
      },
    );
  }
}

class _AuditTab extends StatelessWidget {
  const _AuditTab({required this.logs});

  final List<AuditRecord> logs;

  @override
  Widget build(BuildContext context) {
    if (logs.isEmpty) return const Center(child: Text('Belum ada aktivitas'));
    return ListView.builder(
      itemCount: logs.length,
      itemBuilder: (context, index) {
        final log = logs[index];
        return ListTile(
          title: Text(log.action),
          subtitle: Text(
            '${log.actorUsername} · ${log.entityType} · ${log.createdAt}',
          ),
        );
      },
    );
  }
}