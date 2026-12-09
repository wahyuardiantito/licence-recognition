import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:platrecognition/features/face/face_capture_page.dart';
import 'package:platrecognition/features/face/face_detection_service.dart';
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
  List<PilotVehicle> _vehicles = [];
  List<PilotGateCheck> _checks = [];
  Set<String> _enrolledFaceVehicleIds = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _isLoading = true);
    final accounts = await _db.getAccounts();
    var vehicles = await _db.getVehicles();
    final checks = await _db.getGateChecks();
    var storageUnavailable = false;
    final legacyVehiclesByOwner = <String, List<String>>{};
    for (final vehicle in vehicles) {
      final legacyOwnerId = vehicle.legacyOwnerPersonId;
      if (legacyOwnerId != null && vehicle.ownerReference.trim().isNotEmpty) {
        legacyVehiclesByOwner
            .putIfAbsent(legacyOwnerId, () => <String>[])
            .add(vehicle.id);
      }
    }

    try {
      for (final entry in legacyVehiclesByOwner.entries) {
        await _faceTemplates.migrateLegacyOwnerTemplate(
          legacyOwnerId: entry.key,
          vehicleIds: entry.value,
        );
      }
      if (legacyVehiclesByOwner.isNotEmpty) {
        await _db.clearLegacyOwnerPersonLinks(
          legacyVehiclesByOwner.values.expand((ids) => ids).toList(),
        );
        vehicles = await _db.getVehicles();
      }
    } catch (_) {
      storageUnavailable = true;
    }

    final enrolledFaceVehicleIds = <String>{};
    for (final vehicle in vehicles) {
      try {
        if (await _faceTemplates.read(vehicle.id) != null) {
          enrolledFaceVehicleIds.add(vehicle.id);
        }
      } catch (_) {
        storageUnavailable = true;
      }
    }
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _vehicles = vehicles;
      _checks = checks;
      _enrolledFaceVehicleIds = enrolledFaceVehicleIds;
      _isLoading = false;
    });
    if (storageUnavailable && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Migrasi atau pembacaan template wajah belum berhasil. Periksa template sebelum pemeriksaan.',
          ),
        ),
      );
    }
  }

  Future<void> _enrollVehicleFace(PilotVehicle vehicle) async {
    if (!FaceDetectionService.supportsAutomaticIdentityMatching) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pendaftaran template ditangguhkan sampai model wajah tervalidasi.',
          ),
        ),
      );
      return;
    }

    final consented = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Daftarkan wajah pemilik kendaraan'),
        content: Text(
          'Pastikan ${vehicle.ownerName} memahami dan menyetujui pendaftaran template wajah untuk pilot. Foto diproses di perangkat; embedding disimpan bersama data kendaraan di secure storage lokal.',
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
    if (result?.embedding == null || result?.isReady != true) {
      if (!mounted || result == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message)),
      );
      return;
    }

    try {
      await _faceTemplates.save(vehicle.id, result!.embedding!);
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Template wajah tersimpan untuk ${vehicle.ownerName}'),
        ),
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
    final ownerReference = TextEditingController(
      text: vehicle?.ownerReference ?? '',
    );
    final ownerName = TextEditingController(text: vehicle?.ownerName ?? '');
    var selectedType = vehicle?.vehicleType == 'Motor' ? 'Motor' : 'Mobil';
    var ownerStatus = vehicle?.ownerStatus ?? 'active';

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
                TextField(
                  controller: ownerReference,
                  decoration: const InputDecoration(
                    labelText: 'Nomor identitas/referensi pemilik',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ownerName,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Nama pemilik'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: ownerStatus,
                  decoration: const InputDecoration(
                    labelText: 'Status pemilik',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'active',
                      child: Text('Aktif'),
                    ),
                    DropdownMenuItem(
                      value: 'inactive',
                      child: Text('Nonaktif'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => ownerStatus = value);
                    }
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
      ownerReference.dispose();
      ownerName.dispose();
      return;
    }
    final safePlate = plate.text.trim().toUpperCase();
    final safeModel = model.text.trim();
    final safeOwnerReference = ownerReference.text.trim();
    final safeOwnerName = ownerName.text.trim();
    plate.dispose();
    model.dispose();
    ownerReference.dispose();
    ownerName.dispose();
    if (safePlate.isEmpty ||
        safeOwnerReference.isEmpty ||
        safeOwnerName.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Plat, referensi, dan nama pemilik wajib diisi'),
        ),
      );
      return;
    }

    try {
      if (vehicle == null) {
        await _db.addVehicle(
          const Uuid().v4(),
          safePlate,
          selectedType,
          ownerReference: safeOwnerReference,
          ownerName: safeOwnerName,
          vehicleModel: safeModel,
          ownerStatus: ownerStatus,
        );
      } else {
        final ownerIdentityChanged =
            vehicle.ownerReference != safeOwnerReference ||
            vehicle.ownerName != safeOwnerName;
        if (ownerIdentityChanged) {
          await _faceTemplates.delete(vehicle.id);
        }
        await _db.updateVehicle(
          vehicle.id,
          safePlate,
          selectedType,
          ownerReference: safeOwnerReference,
          ownerName: safeOwnerName,
          vehicleModel: safeModel,
          ownerStatus: ownerStatus,
        );
      }
      await _reload();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Kendaraan tidak dapat disimpan. Periksa nomor plat dan secure storage.',
          ),
        ),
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
      try {
        await action();
        await _reload();
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$title tidak dapat dihapus')),
        );
      }
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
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
              Tab(
                icon: Icon(Icons.directions_car_outlined),
                text: 'Kendaraan & Pemilik',
              ),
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
                if (tabIndex == 2) return const SizedBox.shrink();
                return FloatingActionButton(
                  onPressed: tabIndex == 0
                      ? () => _editAccount()
                      : () => _editVehicle(),
                  tooltip: switch (tabIndex) {
                    0 => 'Tambah petugas',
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
        final ownerActive = vehicle.ownerStatus == 'active';
        final enrolled = _enrolledFaceVehicleIds.contains(vehicle.id);
        return Card(
          child: ListTile(
            leading: CircleAvatar(
              child: Icon(enrolled
                  ? Icons.face_retouching_natural
                  : Icons.directions_car_outlined),
            ),
            title: Text(vehicle.plate),
            subtitle: Text(
              '${vehicle.ownerName} · ${vehicle.ownerReference}\n'
              '${vehicle.vehicleType}${vehicle.vehicleModel.isEmpty ? '' : ' · ${vehicle.vehicleModel}'}\n'
              'Kendaraan ${active ? 'aktif' : 'nonaktif'} · '
              'Pemilik ${ownerActive ? 'aktif' : 'nonaktif'} · '
              '${enrolled ? 'Wajah terdaftar' : 'Belum ada template wajah'}',
            ),
            isThreeLine: true,
            trailing: PopupMenuButton<String>(
              tooltip: 'Aksi kendaraan dan pemilik',
              onSelected: (action) async {
                switch (action) {
                  case 'edit':
                    await _editVehicle(vehicle: vehicle);
                  case 'enroll':
                    await _enrollVehicleFace(vehicle);
                  case 'toggle':
                    await _db.setVehicleStatus(
                      vehicle.id,
                      active ? 'inactive' : 'active',
                    );
                    await _reload();
                  case 'delete':
                    await _confirmDelete(
                      'kendaraan',
                      () async {
                        await _faceTemplates.delete(vehicle.id);
                        await _db.deleteVehicle(vehicle.id);
                      },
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
                  enabled:
                      FaceDetectionService.supportsAutomaticIdentityMatching,
                  value: 'enroll',
                  child: ListTile(
                    leading: const Icon(Icons.face_retouching_natural),
                    title: Text(
                      FaceDetectionService.supportsAutomaticIdentityMatching
                          ? enrolled
                              ? 'Daftarkan ulang wajah'
                              : 'Daftarkan wajah'
                          : 'Pendaftaran wajah ditangguhkan',
                    ),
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
            ? check.faceMatchStatus == 'model_unverified'
                ? 'FaceNet belum tervalidasi · tinjauan manual'
                : 'FaceNet: ${check.faceMatchStatus}'
            : 'Kemiripan wajah ${check.faceSimilarity!.toStringAsFixed(3)} · '
                '${check.faceMatchStatus == 'match' ? 'cocok' : 'tidak cocok'}';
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
