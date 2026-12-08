import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:platrecognition/features/face/face_capture_page.dart';
import 'package:platrecognition/features/face/face_detection_service.dart';
import 'package:platrecognition/features/face/face_embedding_space.dart';
import 'package:platrecognition/features/pilot/pilot_database.dart';
import 'package:platrecognition/features/pilot/pilot_face_template_store.dart';

class PilotAdminPage extends StatefulWidget {
  const PilotAdminPage({
    super.key,
    required this.account,
    required this.onLogout,
  });

  final PilotAccount account;
  final VoidCallback onLogout;

  @override
  State<PilotAdminPage> createState() => _PilotAdminPageState();
}

class _PilotAdminPageState extends State<PilotAdminPage> {
  final _db = PilotDatabase.instance;
  final _faceTemplates = PilotFaceTemplateStore();
  List<PilotAccount> _accounts = [];
  List<PilotPerson> _persons = [];
  List<PilotVehicle> _vehicles = [];
  List<PilotGateCheck> _checks = [];
  Set<String> _enrolledFacePersonIds = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _isLoading = true);
    final accounts = await _db.getAccounts();
    final persons = await _db.getPersons();
    final vehicles = await _db.getVehicles();
    final checks = await _db.getGateChecks();
    final enrolledFacePersonIds = <String>{};
    for (final person in persons) {
      try {
        if (await _faceTemplates.read(person.id) != null) {
          enrolledFacePersonIds.add(person.id);
        }
      } catch (_) {
        // Keep the admin lists usable if device secure storage is unavailable.
      }
    }
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _persons = persons;
      _vehicles = vehicles;
      _checks = checks;
      _enrolledFacePersonIds = enrolledFacePersonIds;
      _isLoading = false;
    });
  }

  Future<void> _editPerson({PilotPerson? person}) async {
    final reference = TextEditingController(text: person?.reference ?? '');
    final name = TextEditingController(text: person?.name ?? '');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(person == null ? 'Tambah Pemilik' : 'Edit Pemilik'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: reference,
              decoration: const InputDecoration(labelText: 'Referensi'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Nama pemilik'),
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
    if (confirmed != true) {
      reference.dispose();
      name.dispose();
      return;
    }

    final safeReference = reference.text.trim();
    final safeName = name.text.trim();
    reference.dispose();
    name.dispose();
    if (safeReference.isEmpty || safeName.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Referensi dan nama wajib diisi')),
      );
      return;
    }

    try {
      if (person == null) {
        await _db.addPerson(const Uuid().v4(), safeReference, safeName);
      } else {
        await _db.updatePerson(person.id, safeReference, safeName);
      }
      await _reload();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Referensi sudah digunakan atau data tidak valid')),
      );
    }
  }

  Future<void> _enrollPersonFace(PilotPerson person) async {
    final consented = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Daftarkan wajah pemilik'),
        content: Text(
          'Pastikan ${person.name} memahami dan menyetujui pendaftaran template wajah untuk pilot. Foto diproses di perangkat; embedding disimpan di secure storage lokal. Skor tidak menentukan akses otomatis.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Lanjutkan'),
          ),
        ],
      ),
    );
    if (consented != true || !mounted) return;

    final result = await Navigator.of(context).push<FaceDetectionResult>(
      MaterialPageRoute(
        builder: (_) => const FaceCapturePage(enableFaceNet: true),
      ),
    );
    if (result == null) return;
    final faceEmbedding = result.embedding;
    if (faceEmbedding == null || !result.isReady) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message)),
      );
      return;
    }

    try {
      final space = await FaceEmbeddingSpace.load();
      if (!space.isUsable(faceEmbedding)) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Embedding wajah tidak valid; ulangi pengambilan foto'),
          ),
        );
        return;
      }
      await _faceTemplates.save(person.id, faceEmbedding);
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Template wajah tersimpan untuk ${person.name}')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Template tidak dapat disimpan di secure storage')),
      );
    }
  }

  Future<void> _editAccount({PilotAccount? account}) async {
    final username = TextEditingController(text: account?.username ?? '');
    final password = TextEditingController(text: account?.password ?? '');
    final displayName = TextEditingController(text: account?.displayName ?? '');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(account == null ? 'Tambah Petugas' : 'Edit Petugas'),
        content: SingleChildScrollView(
          child: Column(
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
                controller: displayName,
                decoration: const InputDecoration(labelText: 'Nama tampilan'),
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

    if (confirmed != true) return;
    final safeUsername = username.text.trim();
    final safePassword = password.text;
    final safeName = displayName.text.trim();
    if (safeUsername.isEmpty || safePassword.isEmpty || safeName.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Username, password, dan nama wajib diisi')),
      );
      return;
    }

    try {
      if (account == null) {
        await _db.addAccount(
          const Uuid().v4(),
          safeUsername,
          safePassword,
          safeName,
        );
      } else {
        await _db.updateAccount(
          account.id,
          safeUsername,
          safePassword,
          safeName,
          account.status,
        );
      }
      await _reload();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Username sudah digunakan atau data tidak valid')),
      );
    }
  }

  Future<void> _editVehicle({PilotVehicle? vehicle}) async {
    final plate = TextEditingController(text: vehicle?.plate ?? '');
    final model = TextEditingController(text: vehicle?.vehicleModel ?? '');
    var selectedType = vehicle?.vehicleType == 'Motor' ? 'Motor' : 'Mobil';
    String? selectedOwnerId = vehicle?.ownerPersonId;
    if (selectedOwnerId == null && _persons.isNotEmpty) {
      selectedOwnerId = _persons.first.id;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(vehicle == null ? 'Tambah Kendaraan' : 'Edit Kendaraan'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: plate,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Nomor plat'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedType,
                  decoration: const InputDecoration(
                    labelText: 'Jenis kendaraan',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Motor', child: Text('Motor')),
                    DropdownMenuItem(value: 'Mobil', child: Text('Mobil')),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => selectedType = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: model,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Tipe/model kendaraan',
                    hintText: 'Contoh: Vario, Beat, Avanza',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedOwnerId,
                  decoration: const InputDecoration(labelText: 'Pemilik'),
                  items: _persons
                      .map((person) => DropdownMenuItem(
                            value: person.id,
                            child: Text(person.name),
                          ))
                      .toList(),
                  onChanged: (value) {
                    setDialogState(() => selectedOwnerId = value);
                  },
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

    if (confirmed != true) {
      plate.dispose();
      model.dispose();
      return;
    }
    final safePlate = plate.text.trim().toUpperCase();
    final safeModel = model.text.trim();
    plate.dispose();
    model.dispose();
    if (safePlate.isEmpty || selectedOwnerId == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Plat dan pemilik wajib dipilih')),
      );
      return;
    }
    final selectedOwner = _persons.firstWhere(
      (person) => person.id == selectedOwnerId,
    );

    try {
      if (vehicle == null) {
        await _db.addVehicle(
          const Uuid().v4(),
          safePlate,
          selectedType,
          selectedOwner.name,
          safeModel,
          selectedOwner.id,
        );
      } else {
        await _db.updateVehicle(
          vehicle.id,
          safePlate,
          selectedType,
          selectedOwner.name,
          safeModel,
          selectedOwner.id,
        );
      }
      await _reload();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nomor plat sudah digunakan atau data tidak valid')),
      );
    }
  }

  Future<void> _confirmDelete(String title, Future<void> Function() action) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Hapus $title'),
        content: const Text('Data yang dihapus tidak dapat dikembalikan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Hapus')),
        ],
      ),
    );
    if (confirmed == true) {
      await action();
      await _reload();
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text('Administrasi - ${widget.account.displayName}'),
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
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(icon: Icon(Icons.badge_outlined), text: 'Petugas'),
              Tab(icon: Icon(Icons.person_pin_outlined), text: 'Pemilik'),
              Tab(icon: Icon(Icons.directions_car_outlined), text: 'Kendaraan'),
              Tab(icon: Icon(Icons.history_rounded), text: 'Log Aktivitas'),
            ],
          ),
        ),
        floatingActionButton: Builder(
          builder: (context) {
            final tabController = DefaultTabController.of(context);
            return AnimatedBuilder(
              animation: tabController,
              builder: (context, _) {
                final tabIndex = tabController.index;
                if (tabIndex == 3) return const SizedBox.shrink();
                return FloatingActionButton(
                  onPressed: tabIndex == 0
                      ? () => _editAccount()
                      : tabIndex == 1
                          ? () => _editPerson()
                          : () => _editVehicle(),
                  tooltip: switch (tabIndex) {
                    0 => 'Tambah petugas',
                    1 => 'Tambah pemilik',
                    _ => 'Tambah kendaraan',
                  },
                  child: const Icon(Icons.add_rounded),
                );
              },
            );
          },
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  _buildAccounts(context),
                  _buildPersons(context),
                  _buildVehicles(context),
                  _buildLogs(context),
                ],
              ),
      ),
    );
  }

  Widget _buildAccounts(BuildContext context) {
    if (_accounts.isEmpty) {
      return const Center(child: Text('Belum ada akun petugas'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _accounts.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final account = _accounts[index];
        final active = account.status == 'active';
        return Card(
          child: ListTile(
            leading: CircleAvatar(
              child: Icon(active
                  ? Icons.person_outline_rounded
                  : Icons.person_off_outlined),
            ),
            title: Text(account.displayName),
            subtitle: Text(
              '${account.username} · ${active ? 'Aktif' : 'Nonaktif'}',
            ),
            trailing: PopupMenuButton<String>(
              tooltip: 'Aksi petugas',
              onSelected: (action) async {
                switch (action) {
                  case 'edit':
                    await _editAccount(account: account);
                  case 'toggle':
                    await _db.setAccountStatus(
                      account.id,
                      active ? 'inactive' : 'active',
                    );
                    await _reload();
                  case 'delete':
                    await _confirmDelete(
                      'akun petugas',
                      () => _db.deleteAccount(account.id),
                    );
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'edit',
                  child: ListTile(
                    leading: Icon(Icons.edit_outlined),
                    title: Text('Edit'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'toggle',
                  child: ListTile(
                    leading: Icon(active
                        ? Icons.block_rounded
                        : Icons.check_circle_outline_rounded),
                    title: Text(active ? 'Nonaktifkan' : 'Aktifkan'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    leading: Icon(Icons.delete_outline_rounded),
                    title: Text('Hapus'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildVehicles(BuildContext context) {
    if (_vehicles.isEmpty) {
      return const Center(child: Text('Belum ada kendaraan terdaftar'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _vehicles.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final vehicle = _vehicles[index];
        final active = vehicle.status == 'active';
        return Card(
          child: ListTile(
            leading: CircleAvatar(
              child: Icon(active
                  ? Icons.directions_car_outlined
                  : Icons.car_crash_outlined),
            ),
            title: Text(vehicle.plate),
            subtitle: Text(
              '${vehicle.ownerName}\n${vehicle.vehicleType}${vehicle.vehicleModel.isEmpty ? '' : ' · ${vehicle.vehicleModel}'} · ${active ? 'Aktif' : 'Nonaktif'}',
            ),
            isThreeLine: true,
            trailing: PopupMenuButton<String>(
              tooltip: 'Aksi kendaraan',
              onSelected: (action) async {
                switch (action) {
                  case 'edit':
                    await _editVehicle(vehicle: vehicle);
                  case 'toggle':
                    await _db.setVehicleStatus(
                      vehicle.id,
                      active ? 'inactive' : 'active',
                    );
                    await _reload();
                  case 'delete':
                    await _confirmDelete(
                      'kendaraan',
                      () => _db.deleteVehicle(vehicle.id),
                    );
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'edit',
                  child: ListTile(
                    leading: Icon(Icons.edit_outlined),
                    title: Text('Edit'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'toggle',
                  child: ListTile(
                    leading: Icon(active
                        ? Icons.block_rounded
                        : Icons.check_circle_outline_rounded),
                    title: Text(active ? 'Nonaktifkan' : 'Aktifkan'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    leading: Icon(Icons.delete_outline_rounded),
                    title: Text('Hapus'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPersons(BuildContext context) {
    if (_persons.isEmpty) {
      return const Center(child: Text('Belum ada data pemilik'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _persons.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final person = _persons[index];
        final active = person.status == 'active';
        final enrolled = _enrolledFacePersonIds.contains(person.id);
        return Card(
          child: ListTile(
            leading: CircleAvatar(
              child: Icon(enrolled
                  ? Icons.face_retouching_natural
                  : Icons.person_outline_rounded),
            ),
            title: Text(person.name),
            subtitle: Text(
              '${person.reference} · ${active ? 'Aktif' : 'Nonaktif'} · ${enrolled ? 'Wajah terdaftar' : 'Belum ada template wajah'}',
            ),
            trailing: PopupMenuButton<String>(
              tooltip: 'Aksi pemilik',
              onSelected: (action) async {
                switch (action) {
                  case 'edit':
                    await _editPerson(person: person);
                  case 'enroll':
                    await _enrollPersonFace(person);
                  case 'toggle':
                    await _db.setPersonStatus(
                      person.id,
                      active ? 'inactive' : 'active',
                    );
                    await _reload();
                  case 'delete':
                    await _confirmDelete('pemilik', () async {
                      await _faceTemplates.delete(person.id);
                      await _db.deletePerson(person.id);
                    });
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'edit',
                  child: ListTile(
                    leading: Icon(Icons.edit_outlined),
                    title: Text('Edit'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'enroll',
                  child: ListTile(
                    leading: const Icon(Icons.face_retouching_natural),
                    title: Text(enrolled ? 'Daftarkan ulang wajah' : 'Daftarkan wajah'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'toggle',
                  child: ListTile(
                    leading: Icon(active
                        ? Icons.block_rounded
                        : Icons.check_circle_outline_rounded),
                    title: Text(active ? 'Nonaktifkan' : 'Aktifkan'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    leading: Icon(Icons.delete_outline_rounded),
                    title: Text('Hapus'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildLogs(BuildContext context) {
    if (_checks.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.history_rounded, size: 44),
            SizedBox(height: 12),
            Text('Belum ada aktivitas kendaraan'),
          ],
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _checks.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final check = _checks[index];
        final allowed = check.decision == 'allow';
        final faceSummary = check.faceSimilarity == null
            ? 'FaceNet: ${check.faceMatchStatus}'
            : 'Cosine similarity ${check.faceSimilarity!.toStringAsFixed(3)} · tinjauan manual';
        return Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: allowed
                  ? Theme.of(context).colorScheme.primaryContainer
                  : Theme.of(context).colorScheme.secondaryContainer,
              child: Icon(allowed
                  ? Icons.check_circle_outline
                  : Icons.manage_search_rounded),
            ),
            title: Text(check.plate ?? 'Plat tidak terbaca'),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${allowed ? 'Diizinkan' : 'Ditinjau'} · ${check.operatorName} (${check.operatorUsername})'),
                Text(faceSummary),
                Text(check.reason),
                Text(check.createdAt),
              ],
            ),
            isThreeLine: true,
          ),
        );
      },
    );
  }
}
