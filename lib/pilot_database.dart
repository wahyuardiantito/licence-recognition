import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

class PilotAccount {
  const PilotAccount({
    required this.id,
    required this.username,
    required this.password,
    required this.displayName,
    required this.role,
    required this.status,
  });

  final String id;
  final String username;
  final String password;
  final String displayName;
  final String role;
  final String status;
}

class PilotPerson {
  const PilotPerson({required this.id, required this.reference, required this.name, required this.status});

  final String id;
  final String reference;
  final String name;
  final String status;
}

class PilotVehicle {
  const PilotVehicle({
    required this.id,
    required this.plate,
    required this.vehicleType,
    required this.vehicleModel,
    required this.ownerName,
    required this.status,
  });

  final String id;
  final String plate;
  final String vehicleType;
  final String vehicleModel;
  final String ownerName;
  final String status;
}

class PilotAuthorization {
  const PilotAuthorization({required this.id, required this.vehicleId, required this.personId, required this.status});

  final String id;
  final String vehicleId;
  final String personId;
  final String status;
}

class PilotGateCheck {
  const PilotGateCheck({
    required this.id,
    required this.plate,
    required this.ocrConfidence,
    required this.faceQuality,
    required this.result,
    required this.reason,
    required this.decision,
    required this.createdAt,
    this.operatorUsername = 'petugas',
    this.operatorName = 'Petugas',
  });

  final String id;
  final String? plate;
  final double? ocrConfidence;
  final String faceQuality;
  final String result;
  final String reason;
  final String decision;
  final String createdAt;
  final String operatorUsername;
  final String operatorName;
}

class PilotDatabase {
  PilotDatabase._();

  static final PilotDatabase instance = PilotDatabase._();
  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    final directory = await getApplicationDocumentsDirectory();
    final path = p.join(directory.path, 'campus_gate_pilot.db');
    _database = await openDatabase(
      path,
      version: 3,
      onCreate: _createSchema,
      onUpgrade: _upgradeSchema,
    );
    await seedDemo();
    return _database!;
  }

  Future<void> _createSchema(Database db, int version) async {
    await db.execute('''
      CREATE TABLE pilot_account (
        id TEXT PRIMARY KEY,
        username TEXT UNIQUE NOT NULL,
        password TEXT NOT NULL,
        display_name TEXT NOT NULL,
        role TEXT NOT NULL,
        status TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE pilot_person (
        id TEXT PRIMARY KEY,
        reference TEXT UNIQUE NOT NULL,
        name TEXT NOT NULL,
        status TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE pilot_vehicle (
        id TEXT PRIMARY KEY,
        plate TEXT UNIQUE NOT NULL,
        vehicle_type TEXT NOT NULL,
        vehicle_model TEXT NOT NULL DEFAULT '',
        owner_name TEXT NOT NULL,
        status TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE pilot_authorization (
        id TEXT PRIMARY KEY,
        vehicle_id TEXT NOT NULL,
        person_id TEXT NOT NULL,
        status TEXT NOT NULL,
        FOREIGN KEY(vehicle_id) REFERENCES pilot_vehicle(id) ON DELETE CASCADE,
        FOREIGN KEY(person_id) REFERENCES pilot_person(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE pilot_gate_check (
        id TEXT PRIMARY KEY,
        plate TEXT,
        ocr_confidence REAL,
        face_quality TEXT NOT NULL,
        result TEXT NOT NULL,
        reason TEXT NOT NULL,
        decision TEXT NOT NULL,
        created_at TEXT NOT NULL,
        operator_username TEXT NOT NULL DEFAULT 'petugas',
        operator_name TEXT NOT NULL DEFAULT 'Petugas'
      )
    ''');
  }

  Future<void> _upgradeSchema(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS pilot_account (
          id TEXT PRIMARY KEY,
          username TEXT UNIQUE NOT NULL,
          password TEXT NOT NULL,
          display_name TEXT NOT NULL,
          role TEXT NOT NULL,
          status TEXT NOT NULL
        )
      ''');
      await db.execute('ALTER TABLE pilot_vehicle ADD COLUMN owner_name TEXT NOT NULL DEFAULT \'Pengguna Demo\'');
      await db.execute("ALTER TABLE pilot_gate_check ADD COLUMN operator_username TEXT NOT NULL DEFAULT 'petugas'");
      await db.execute("ALTER TABLE pilot_gate_check ADD COLUMN operator_name TEXT NOT NULL DEFAULT 'Petugas'");
    }
    if (oldVersion < 3) {
      await db.execute(
        "ALTER TABLE pilot_vehicle ADD COLUMN vehicle_model TEXT NOT NULL DEFAULT ''",
      );
      await db.execute('''
        UPDATE pilot_vehicle
        SET vehicle_model = CASE
              WHEN LOWER(TRIM(vehicle_type)) IN ('motor', 'mobil') THEN ''
              ELSE vehicle_type
            END,
            vehicle_type = CASE
              WHEN LOWER(TRIM(vehicle_type)) = 'motor' THEN 'Motor'
              ELSE 'Mobil'
            END
      ''');
    }
  }

  Future<void> seedDemo() async {
    final db = await database;
    await db.insert(
      'pilot_account',
      {
        'id': 'pilot-admin',
        'username': 'admin',
        'password': 'password123',
        'display_name': 'Administrator Pilot',
        'role': 'admin',
        'status': 'active',
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'pilot_account',
      {
        'id': 'pilot-officer',
        'username': 'petugas',
        'password': 'password123',
        'display_name': 'Petugas Pilot',
        'role': 'officer',
        'status': 'active',
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'pilot_person',
      {
        'id': 'pilot-person-1',
        'reference': 'DEMO-0001',
        'name': 'Pengguna Demo',
        'status': 'active',
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'pilot_vehicle',
      {
        'id': 'pilot-vehicle-1',
        'plate': 'B 1234 XYZ',
        'vehicle_type': 'Mobil',
        'vehicle_model': '',
        'owner_name': 'Pengguna Demo',
        'status': 'active',
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'pilot_authorization',
      {
        'id': 'pilot-auth-1',
        'vehicle_id': 'pilot-vehicle-1',
        'person_id': 'pilot-person-1',
        'status': 'active',
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<PilotAccount?> authenticateAccount(String username, String password) async {
    final db = await database;
    final rows = await db.query(
      'pilot_account',
      where: 'username = ? AND password = ? AND status = ?',
      whereArgs: [username, password, 'active'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return PilotAccount(
      id: row['id'] as String,
      username: row['username'] as String,
      password: row['password'] as String,
      displayName: row['display_name'] as String,
      role: row['role'] as String,
      status: row['status'] as String,
    );
  }

  Future<List<PilotAccount>> getAccounts() async {
    final db = await database;
    final rows = await db.query(
      'pilot_account',
      where: 'role = ?',
      whereArgs: ['officer'],
      orderBy: 'username',
    );
    return rows.map((row) => PilotAccount(
      id: row['id'] as String,
      username: row['username'] as String,
      password: row['password'] as String,
      displayName: row['display_name'] as String,
      role: row['role'] as String,
      status: row['status'] as String,
    )).toList();
  }

  Future<void> addAccount(String id, String username, String password, String displayName) async {
    final db = await database;
    await db.insert('pilot_account', {
      'id': id,
      'username': username,
      'password': password,
      'display_name': displayName,
      'role': 'officer',
      'status': 'active',
    });
  }

  Future<void> updateAccount(String id, String username, String password, String displayName, String status) async {
    final db = await database;
    await db.update(
      'pilot_account',
      {'username': username, 'password': password, 'display_name': displayName, 'status': status},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> setAccountStatus(String id, String status) async {
    final db = await database;
    await db.update('pilot_account', {'status': status}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteAccount(String id) async {
    final db = await database;
    await db.delete('pilot_account', where: 'id = ? AND role = ?', whereArgs: [id, 'officer']);
  }

  Future<List<PilotPerson>> getPersons() async {
    final db = await database;
    final rows = await db.query('pilot_person', orderBy: 'name');
    return rows.map((row) => PilotPerson(
      id: row['id'] as String,
      reference: row['reference'] as String,
      name: row['name'] as String,
      status: row['status'] as String,
    )).toList();
  }

  Future<void> addPerson(String id, String reference, String name) async {
    final db = await database;
    await db.insert('pilot_person', {
      'id': id,
      'reference': reference,
      'name': name,
      'status': 'active',
    });
  }

  Future<void> setPersonStatus(String id, String status) async {
    final db = await database;
    await db.update('pilot_person', {'status': status}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deletePerson(String id) async {
    final db = await database;
    await db.delete('pilot_person', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<PilotVehicle>> getVehicles() async {
    final db = await database;
    final rows = await db.query('pilot_vehicle', orderBy: 'plate');
    return rows.map((row) => PilotVehicle(
      id: row['id'] as String,
      plate: row['plate'] as String,
      vehicleType: row['vehicle_type'] as String,
      vehicleModel: row['vehicle_model'] as String,
      ownerName: row['owner_name'] as String,
      status: row['status'] as String,
    )).toList();
  }

  Future<void> addVehicle(
    String id,
    String plate,
    String vehicleType,
    [
    String ownerName = 'Pengguna Demo',
    String vehicleModel = '',
  ]) async {
    final db = await database;
    final normalizedType = _normalizeVehicleType(vehicleType);
    final normalizedModel = vehicleModel.trim().isNotEmpty
        ? vehicleModel.trim()
        : _isVehicleType(vehicleType)
            ? ''
            : vehicleType.trim();
    await db.insert('pilot_vehicle', {
      'id': id,
      'plate': plate,
      'vehicle_type': normalizedType,
      'vehicle_model': normalizedModel,
      'owner_name': ownerName,
      'status': 'active',
    });
  }

  Future<void> updateVehicle(
    String id,
    String plate,
    String vehicleType,
    String ownerName,
    String vehicleModel,
  ) async {
    final db = await database;
    await db.update(
      'pilot_vehicle',
      {
        'plate': plate,
        'vehicle_type': _normalizeVehicleType(vehicleType),
        'vehicle_model': vehicleModel.trim(),
        'owner_name': ownerName,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  bool _isVehicleType(String value) {
    final normalized = value.trim().toLowerCase();
    return normalized == 'motor' || normalized == 'mobil';
  }

  String _normalizeVehicleType(String value) {
    return value.trim().toLowerCase() == 'motor' ? 'Motor' : 'Mobil';
  }

  Future<void> setVehicleStatus(String id, String status) async {
    final db = await database;
    await db.update('pilot_vehicle', {'status': status}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteVehicle(String id) async {
    final db = await database;
    await db.delete('pilot_authorization', where: 'vehicle_id = ?', whereArgs: [id]);
    await db.delete('pilot_vehicle', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<PilotAuthorization>> getAuthorizations() async {
    final db = await database;
    final rows = await db.query('pilot_authorization', orderBy: 'id');
    return rows.map((row) => PilotAuthorization(
      id: row['id'] as String,
      vehicleId: row['vehicle_id'] as String,
      personId: row['person_id'] as String,
      status: row['status'] as String,
    )).toList();
  }

  Future<void> addAuthorization(String id, String vehicleId, String personId) async {
    final db = await database;
    await db.insert('pilot_authorization', {
      'id': id,
      'vehicle_id': vehicleId,
      'person_id': personId,
      'status': 'active',
    });
  }

  Future<void> setAuthorizationStatus(String id, String status) async {
    final db = await database;
    await db.update('pilot_authorization', {'status': status}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteAuthorization(String id) async {
    final db = await database;
    await db.delete('pilot_authorization', where: 'id = ?', whereArgs: [id]);
  }

  Future<String> lookupPlate(String plate) async {
    final db = await database;
    final vehicleRows = await db.query(
      'pilot_vehicle',
      where: 'plate = ? AND status = ?',
      whereArgs: [plate, 'active'],
      limit: 1,
    );
    if (vehicleRows.isEmpty) return 'not_registered';

    final vehicle = vehicleRows.first;
    final ownerName = (vehicle['owner_name'] as String?)?.trim() ?? '';
    if (ownerName.isNotEmpty) return 'registered';

    final vehicleId = vehicle['id'] as String;
    final authorizationRows = await db.query(
      'pilot_authorization',
      where: 'vehicle_id = ? AND status = ?',
      whereArgs: [vehicleId, 'active'],
      limit: 1,
    );
    return authorizationRows.isEmpty ? 'needs_review' : 'registered';
  }

  Future<void> addGateCheck(PilotGateCheck check) async {
    final db = await database;
    await db.insert('pilot_gate_check', {
      'id': check.id,
      'plate': check.plate,
      'ocr_confidence': check.ocrConfidence,
      'face_quality': check.faceQuality,
      'result': check.result,
      'reason': check.reason,
      'decision': check.decision,
      'created_at': check.createdAt,
      'operator_username': check.operatorUsername,
      'operator_name': check.operatorName,
    });
  }

  Future<List<PilotGateCheck>> getGateChecks() async {
    final db = await database;
    final rows = await db.query('pilot_gate_check', orderBy: 'created_at DESC');
    return rows.map((row) => PilotGateCheck(
      id: row['id'] as String,
      plate: row['plate'] as String?,
      ocrConfidence: row['ocr_confidence'] as double?,
      faceQuality: row['face_quality'] as String,
      result: row['result'] as String,
      reason: row['reason'] as String,
      decision: row['decision'] as String,
      createdAt: row['created_at'] as String,
      operatorUsername: row['operator_username'] as String,
      operatorName: row['operator_name'] as String,
    )).toList();
  }

  Future<void> resetPilotData() async {
    final db = await database;
    await db.delete('pilot_gate_check');
    await db.delete('pilot_authorization');
    await db.delete('pilot_vehicle');
    await db.delete('pilot_person');
    await seedDemo();
  }
}
