import 'package:flutter/material.dart';

import 'package:platrecognition/features/admin/admin_api.dart';
import 'package:platrecognition/features/admin/admin_models.dart';
import 'package:platrecognition/features/gate/gate_api.dart';

class AdminPage extends StatefulWidget {
  const AdminPage({
    super.key,
    required this.token,
    required this.onLogout,
  });

  final String token;
  final VoidCallback onLogout;

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  final _api = AdminApi();
  List<PersonRecord> _persons = [];
  List<VehicleRecord> _vehicles = [];
  List<AuthorizationRecord> _authorizations = [];
  bool _isLoading = true;
  String? _error;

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
      final persons = await _api.getPersons(widget.token);
      final vehicles = await _api.getVehicles(widget.token);
      final authorizations = await _api.getAuthorizations(widget.token);
      if (!mounted) return;
      setState(() {
        _persons = persons;
        _vehicles = vehicles;
        _authorizations = authorizations;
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
        _error = 'Tidak dapat memuat registrasi';
        _isLoading = false;
      });
    }
  }

  Future<void> _createPerson() async {
    final reference = TextEditingController();
    final name = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tambah Orang'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: reference,
              decoration: const InputDecoration(labelText: 'Referensi kampus sintetis'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Nama tampilan'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Tambah')),
        ],
      ),
    );
    if (result != true) return;
    try {
      await _api.createPerson(widget.token, reference.text.trim(), name.text.trim());
      await _reload();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _createVehicle() async {
    final plate = TextEditingController();
    final type = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tambah Kendaraan'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: plate,
              decoration: const InputDecoration(labelText: 'Nomor plat'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: type,
              decoration: const InputDecoration(labelText: 'Jenis (opsional)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Tambah')),
        ],
      ),
    );
    if (result != true) return;
    try {
      await _api.createVehicle(
        widget.token,
        plate.text.trim(),
        type.text.trim().isEmpty ? null : type.text.trim(),
      );
      await _reload();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _createAuthorization() async {
    String? vehicleId;
    String? personId;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Tambah Otorisasi'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: vehicleId,
                decoration: const InputDecoration(labelText: 'Kendaraan'),
                items: _vehicles.map((item) => DropdownMenuItem(
                  value: item.id,
                  child: Text(item.plateNumber),
                )).toList(),
                onChanged: (value) => setDialogState(() => vehicleId = value),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: personId,
                decoration: const InputDecoration(labelText: 'Orang'),
                items: _persons.map((item) => DropdownMenuItem(
                  value: item.id,
                  child: Text(item.displayName),
                )).toList(),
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
    if (result != true || vehicleId == null || personId == null) return;
    try {
      await _api.createAuthorization(widget.token, vehicleId!, personId!);
      await _reload();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Administrasi Registrasi'),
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
            tabs: [
              Tab(icon: Icon(Icons.people_outline_rounded), text: 'Orang'),
              Tab(icon: Icon(Icons.directions_car_outlined), text: 'Kendaraan'),
              Tab(icon: Icon(Icons.verified_user_outlined), text: 'Otorisasi'),
            ],
          ),
        ),
        floatingActionButton: Builder(
          builder: (context) {
            final index = DefaultTabController.of(context).index;
            return FloatingActionButton(
              onPressed: index == 0
                  ? _createPerson
                  : index == 1
                      ? _createVehicle
                      : _createAuthorization,
              tooltip: 'Tambah registrasi',
              child: const Icon(Icons.add_rounded),
            );
          },
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text(_error!))
                : TabBarView(
                    children: [
                      _PersonList(
                        persons: _persons,
                        onDeactivate: (person) async {
                          await _api.updatePerson(
                            widget.token,
                            person.id,
                            {'status': 'inactive'},
                          );
                          await _reload();
                        },
                      ),
                      _VehicleList(
                        vehicles: _vehicles,
                        onDeactivate: (vehicle) async {
                          await _api.updateVehicle(
                            widget.token,
                            vehicle.id,
                            {'registration_status': 'inactive'},
                          );
                          await _reload();
                        },
                      ),
                      _AuthorizationList(
                        authorizations: _authorizations,
                        onDeactivate: (authorization) async {
                          await _api.updateAuthorization(
                            widget.token,
                            authorization.id,
                            'inactive',
                          );
                          await _reload();
                        },
                      ),
                    ],
                  ),
      ),
    );
  }
}

class _PersonList extends StatelessWidget {
  const _PersonList({required this.persons, required this.onDeactivate});

  final List<PersonRecord> persons;
  final Future<void> Function(PersonRecord) onDeactivate;

  @override
  Widget build(BuildContext context) {
    if (persons.isEmpty) return const Center(child: Text('Belum ada data orang'));
    return ListView.builder(
      itemCount: persons.length,
      itemBuilder: (context, index) {
        final person = persons[index];
        return ListTile(
          title: Text(person.displayName),
          subtitle: Text('${person.campusReference} · ${person.status}'),
          trailing: person.status == 'active'
              ? IconButton(
                  tooltip: 'Nonaktifkan',
                  onPressed: () => onDeactivate(person),
                  icon: const Icon(Icons.block_rounded),
                )
              : null,
        );
      },
    );
  }
}

class _VehicleList extends StatelessWidget {
  const _VehicleList({required this.vehicles, required this.onDeactivate});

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
          subtitle: Text('${vehicle.vehicleType ?? 'tanpa jenis'} · ${vehicle.registrationStatus}'),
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

class _AuthorizationList extends StatelessWidget {
  const _AuthorizationList({required this.authorizations, required this.onDeactivate});

  final List<AuthorizationRecord> authorizations;
  final Future<void> Function(AuthorizationRecord) onDeactivate;

  @override
  Widget build(BuildContext context) {
    if (authorizations.isEmpty) return const Center(child: Text('Belum ada otorisasi'));
    return ListView.builder(
      itemCount: authorizations.length,
      itemBuilder: (context, index) {
        final authorization = authorizations[index];
        return ListTile(
          title: Text(authorization.authorizationType),
          subtitle: Text('Kendaraan ${authorization.vehicleId} · Orang ${authorization.personId}\n${authorization.status}'),
          isThreeLine: true,
          trailing: authorization.status == 'active'
              ? IconButton(
                  tooltip: 'Cabut otorisasi',
                  onPressed: () => onDeactivate(authorization),
                  icon: const Icon(Icons.link_off_rounded),
                )
              : null,
        );
      },
    );
  }
}
