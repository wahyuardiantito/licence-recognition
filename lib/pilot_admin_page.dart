import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'pilot_database.dart';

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
  List<PilotAccount> _accounts = [];
  List<PilotVehicle> _vehicles = [];
  List<PilotGateCheck> _checks = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _isLoading = true);
    final accounts = await _db.getAccounts();
    final vehicles = await _db.getVehicles();
    final checks = await _db.getGateChecks();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _vehicles = vehicles;
      _checks = checks;
      _isLoading = false;
    });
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
    final owner = TextEditingController(text: vehicle?.ownerName ?? '');
    var selectedType = vehicle?.vehicleType == 'Motor' ? 'Motor' : 'Mobil';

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
                  controller: owner,
                  decoration: const InputDecoration(labelText: 'Nama pemilik'),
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
      owner.dispose();
      return;
    }
    final safePlate = plate.text.trim().toUpperCase();
    final safeModel = model.text.trim();
    final safeOwner = owner.text.trim();
    plate.dispose();
    model.dispose();
    owner.dispose();
    if (safePlate.isEmpty || safeOwner.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Plat dan nama pemilik wajib diisi')),
      );
      return;
    }

    try {
      if (vehicle == null) {
        await _db.addVehicle(
          const Uuid().v4(),
          safePlate,
          selectedType,
          safeOwner,
          safeModel,
        );
      } else {
        await _db.updateVehicle(
          vehicle.id,
          safePlate,
          selectedType,
          safeOwner,
          safeModel,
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
            tabs: [
              Tab(icon: Icon(Icons.badge_outlined), text: 'Petugas'),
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
                if (tabIndex == 2) return const SizedBox.shrink();
                return FloatingActionButton(
                  onPressed: tabIndex == 0
                      ? () => _editAccount()
                      : () => _editVehicle(),
                  tooltip: tabIndex == 0
                      ? 'Tambah petugas'
                      : 'Tambah kendaraan',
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
            subtitle: Text(
              '${allowed ? 'Diizinkan' : 'Ditinjau'} · ${check.operatorName} (${check.operatorUsername})\n${check.reason}\n${check.createdAt}',
            ),
            isThreeLine: true,
          ),
        );
      },
    );
  }
}
