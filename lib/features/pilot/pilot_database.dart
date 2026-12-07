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

class PilotVehicle {
  const PilotVehicle({
    required this.id,
    required this.plate,
    required this.vehicleType,
    required this.vehicleModel,
    required this.ownerReference,
    required this.ownerName,
    required this.ownerStatus,
    required this.status,
    this.legacyOwnerPersonId,
  });

  final String id;
  final String plate;
  final String vehicleType;
  final String vehicleModel;
  final String ownerReference;
  final String ownerName;
  final String ownerStatus;
  final String status;
  final String? legacyOwnerPersonId;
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
    this.faceMatchStatus = 'not_checked',
    this.faceSimilarity,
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
  final String faceMatchStatus;
  final double? faceSimilarity;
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
      version: 5,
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
        owner_reference TEXT NOT NULL DEFAULT '',
        owner_name TEXT NOT NULL,
        owner_status TEXT NOT NULL DEFAULT 'active',
        owner_person_id TEXT,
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
        operator_name TEXT NOT NULL DEFAULT 'Petugas',
        face_match_status TEXT NOT NULL DEFAULT 'not_checked',
        face_similarity REAL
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
    if (oldVersion < 4) {
      await db.execute('ALTER TABLE pilot_vehicle ADD COLUMN owner_person_id TEXT');
      await db.execute(
        "ALTER TABLE pilot_gate_check ADD COLUMN face_match_status TEXT NOT NULL DEFAULT 'not_checked'",
      );
      await db.execute(
        'ALTER TABLE pilot_gate_check ADD COLUMN face_similarity REAL',
      );
      await db.execute('''
        UPDATE pilot_vehicle
        SET owner_person_id = (
          SELECT MIN(pilot_person.id)
          FROM pilot_person
          WHERE pilot_person.name = pilot_vehicle.owner_name
          HAVING COUNT(*) = 1
        )
      ''');
    }
    if (oldVersion < 5) {
      await db.execute(
        "ALTER TABLE pilot_vehicle ADD COLUMN owner_reference TEXT NOT NULL DEFAULT ''",
      );
      await db.execute(
        "ALTER TABLE pilot_vehicle ADD COLUMN owner_status TEXT NOT NULL DEFAULT 'active'",
      );
      await db.execute('''
        UPDATE pilot_vehicle
        SET owner_person_id = (
          SELECT pilot_authorization.person_id
          FROM pilot_authorization
          JOIN pilot_person
            ON pilot_person.id = pilot_authorization.person_id
           AND pilot_person.status = 'active'
          WHERE pilot_authorization.vehicle_id = pilot_vehicle.id
            AND pilot_authorization.status = 'active'
          GROUP BY pilot_authorization.person_id
          HAVING COUNT(*) > 0
        ),
        owner_reference = (
          SELECT pilot_person.reference
          FROM pilot_authorization
          JOIN pilot_person
            ON pilot_person.id = pilot_authorization.person_id
           AND pilot_person.status = 'active'
          WHERE pilot_authorization.vehicle_id = pilot_vehicle.id
            AND pilot_authorization.status = 'active'
          GROUP BY pilot_authorization.person_id
          HAVING COUNT(*) > 0
        ),
        owner_name = (
          SELECT pilot_person.name
          FROM pilot_authorization
          JOIN pilot_person
            ON pilot_person.id = pilot_authorization.person_id
           AND pilot_person.status = 'active'
          WHERE pilot_authorization.vehicle_id = pilot_vehicle.id
            AND pilot_authorization.status = 'active'
          GROUP BY pilot_authorization.person_id
          HAVING COUNT(*) > 0
        ),
        owner_status = (
          SELECT pilot_person.status
          FROM pilot_authorization
          JOIN pilot_person
            ON pilot_person.id = pilot_authorization.person_id
           AND pilot_person.status = 'active'
          WHERE pilot_authorization.vehicle_id = pilot_vehicle.id
            AND pilot_authorization.status = 'active'
          GROUP BY pilot_authorization.person_id
          HAVING COUNT(*) > 0
        )
        WHERE owner_person_id IS NULL
          AND (
            SELECT COUNT(DISTINCT pilot_authorization.person_id)
            FROM pilot_authorization
            JOIN pilot_person
              ON pilot_person.id = pilot_authorization.person_id
             AND pilot_person.status = 'active'
            WHERE pilot_authorization.vehicle_id = pilot_vehicle.id
              AND pilot_authorization.status = 'active'
          ) = 1
      ''');
      await db.execute('''
        UPDATE pilot_vehicle
        SET owner_reference = (
              SELECT pilot_person.reference FROM pilot_person
              WHERE pilot_person.id = pilot_vehicle.owner_person_id
            ),
            owner_name = (
              SELECT pilot_person.name FROM pilot_person
              WHERE pilot_person.id = pilot_vehicle.owner_person_id
            ),
            owner_status = (
              SELECT pilot_person.status FROM pilot_person
              WHERE pilot_person.id = pilot_vehicle.owner_person_id
            )
        WHERE owner_person_id IS NOT NULL
          AND owner_reference = ''
          AND (
            SELECT COUNT(*) FROM pilot_person
            WHERE pilot_person.name = pilot_vehicle.owner_name
          ) = 1
          AND EXISTS (
            SELECT 1 FROM pilot_person
            WHERE pilot_person.id = pilot_vehicle.owner_person_id
              AND pilot_person.name = pilot_vehicle.owner_name
          )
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
      'pilot_vehicle',
      {
        'id': 'pilot-vehicle-1',
        'plate': 'B 1234 XYZ',
        'vehicle_type': 'Mobil',
        'vehicle_model': '',
        'owner_reference': 'DEMO-0001',
        'owner_name': 'Pengguna Demo',
        'owner_status': 'active',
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

  Future<void> clearLegacyOwnerPersonLinks(List<String> vehicleIds) async {
    if (vehicleIds.isEmpty) return;
    final db = await database;
    final placeholders = List.filled(vehicleIds.length, '?').join(', ');
    await db.update(
      'pilot_vehicle',
      {'owner_person_id': null},
      where: 'id IN ($placeholders) AND owner_person_id IS NOT NULL',
      whereArgs: vehicleIds,
    );
  }

  Future<List<PilotVehicle>> getVehicles() async {
    final db = await database;
    final rows = await db.query('pilot_vehicle', orderBy: 'plate');
    return rows.map((row) => PilotVehicle(
      id: row['id'] as String,
      plate: row['plate'] as String,
      vehicleType: row['vehicle_type'] as String,
      vehicleModel: row['vehicle_model'] as String,
      ownerReference: row['owner_reference'] as String,
      ownerName: row['owner_name'] as String,
      ownerStatus: row['owner_status'] as String,
      status: row['status'] as String,
      legacyOwnerPersonId: row['owner_person_id'] as String?,
    )).toList();
  }

  Future<void> addVehicle(
    String id,
    String plate,
    String vehicleType, {
    required String ownerReference,
    required String ownerName,
    required String vehicleModel,
    required String ownerStatus,
  }) async {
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
      'owner_reference': ownerReference,
      'owner_name': ownerName,
      'owner_status': ownerStatus,
      'owner_person_id': null,
      'status': 'active',
    });
  }

  Future<void> updateVehicle(
    String id,
    String plate,
    String vehicleType, {
    required String ownerReference,
    required String ownerName,
    required String vehicleModel,
    required String ownerStatus,
  }) async {
    final db = await database;
    await db.update(
      'pilot_vehicle',
      {
        'plate': plate,
        'vehicle_type': _normalizeVehicleType(vehicleType),
        'vehicle_model': vehicleModel.trim(),
        'owner_reference': ownerReference,
        'owner_name': ownerName,
        'owner_status': ownerStatus,
        'owner_person_id': null,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<PilotVehicle?> getVehicleByPlate(String plate) async {
    final db = await database;
    final rows = await db.query(
      'pilot_vehicle',
      where: 'plate = ? AND status = ?',
      whereArgs: [plate.trim().toUpperCase(), 'active'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return PilotVehicle(
      id: row['id'] as String,
      plate: row['plate'] as String,
      vehicleType: row['vehicle_type'] as String,
      vehicleModel: row['vehicle_model'] as String,
      ownerReference: row['owner_reference'] as String,
      ownerName: row['owner_name'] as String,
      ownerStatus: row['owner_status'] as String,
      status: row['status'] as String,
      legacyOwnerPersonId: row['owner_person_id'] as String?,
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
    final ownerReference = (vehicle['owner_reference'] as String).trim();
    final ownerName = (vehicle['owner_name'] as String).trim();
    final ownerStatus = vehicle['owner_status'] as String;
    if (ownerReference.isEmpty || ownerName.isEmpty || ownerStatus != 'active') {
      return 'needs_review';
    }
    return 'registered';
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
      'face_match_status': check.faceMatchStatus,
      'face_similarity': check.faceSimilarity,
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
      faceMatchStatus: row['face_match_status'] as String,
      faceSimilarity: (row['face_similarity'] as num?)?.toDouble(),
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
