import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

// ======================================================
// EXCEPTIONS
// ======================================================

class DuplicateEmailException implements Exception {
  const DuplicateEmailException();

  @override
  String toString() => 'DuplicateEmailException';
}

// ======================================================
// DATABASE HELPER
// ======================================================

class DatabaseHelper {
  DatabaseHelper._();

  static final DatabaseHelper instance = DatabaseHelper._();

  // Version 1: users, children, measurements, recipes, favourites.
  // Version 2: food allergies, doctor plans and nutrition tables.
  static const int _version = 2;

  static Future<Database>? _opening;
  static final Random _random = Random.secure();
  static int _idCounter = 0;

  Future<Database> get database async {
    final pending = _opening ??= _open();

    try {
      return await pending;
    } catch (_) {
      // Allow a later call to try opening the database again.
      if (identical(_opening, pending)) _opening = null;
      rethrow;
    }
  }

  Future<Database> _open() async {
    final databasePath = await getDatabasesPath();
    final dbPath = path.join(databasePath, 'sicilik.db');

    return openDatabase(
      dbPath,
      version: _version,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _createDatabase,
      onUpgrade: _upgradeDatabase,
    );
  }

  // ====================================================
  // CREATE / UPGRADE TABLES
  // ====================================================

  Future<void> _createDatabase(Database db, int version) async {
    await db.execute('''
      CREATE TABLE users (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        email TEXT NOT NULL COLLATE NOCASE UNIQUE,
        password_hash TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE growth_children (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        name TEXT NOT NULL,
        birth TEXT,
        sex TEXT,
        food_allergies TEXT,
        nutrition_plans TEXT,
        created_at TEXT NOT NULL,
        FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE growth_measurements (
        id TEXT PRIMARY KEY,
        child_id TEXT NOT NULL,
        date TEXT NOT NULL,
        height REAL,
        weight REAL,
        method TEXT,
        created_at TEXT NOT NULL,
        FOREIGN KEY (child_id) REFERENCES growth_children(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE recipes (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        recipe_data TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE favourites (
        user_id TEXT NOT NULL,
        recipe_id TEXT NOT NULL,
        created_at TEXT NOT NULL,
        PRIMARY KEY (user_id, recipe_id),
        FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
        FOREIGN KEY (recipe_id) REFERENCES recipes(id) ON DELETE CASCADE
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_children_user ON growth_children(user_id)',
    );
    await db.execute(
      'CREATE INDEX idx_measurements_child ON growth_measurements(child_id)',
    );
    await db.execute(
      'CREATE INDEX idx_favourites_user ON favourites(user_id)',
    );

    await _createNutritionTables(db);
  }

  Future<void> _createNutritionTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS nutrition_days (
        child_id TEXT NOT NULL,
        day TEXT NOT NULL,
        water_ml INTEGER,
        milk_ml INTEGER,
        PRIMARY KEY (child_id, day),
        FOREIGN KEY (child_id) REFERENCES growth_children(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS nutrition_intake (
        child_id TEXT NOT NULL,
        day TEXT NOT NULL,
        meal_id TEXT NOT NULL,
        fraction REAL NOT NULL,
        nutrition TEXT,
        updated_at TEXT NOT NULL,
        PRIMARY KEY (child_id, day, meal_id),
        FOREIGN KEY (child_id) REFERENCES growth_children(id) ON DELETE CASCADE
      )
    ''');
  }

  Future<void> _upgradeDatabase(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await db.execute(
        'ALTER TABLE growth_children ADD COLUMN food_allergies TEXT',
      );
      await db.execute(
        'ALTER TABLE growth_children ADD COLUMN nutrition_plans TEXT',
      );
      await _createNutritionTables(db);
    }
  }

  // ====================================================
  // HELPER METHODS
  // ====================================================

  String _newId() {
    final time = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final counter = (_idCounter++).toRadixString(36);
    final salt = _random.nextInt(1 << 32).toRadixString(36);
    return '$time$counter$salt';
  }

  String _now() => DateTime.now().toIso8601String();

  List<dynamic> _decodeList(Object? raw) {
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) return decoded;
      } catch (_) {}
    }
    return [];
  }

  Map<String, dynamic> _decodeMap(Object? raw) {
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return {};
  }

  double? _toDouble(Object? value) => value == null ? null : (value as num).toDouble();

  // ====================================================
  // USER / ACCOUNT METHODS
  // ====================================================

  // passwordHash must be generated by the authentication layer.
  Future<String> createAccount({
    required String name,
    required String email,
    required String passwordHash,
  }) async {
    final db = await database;
    final id = _newId();
    final now = _now();

    try {
      await db.insert('users', {
        'id': id,
        'name': name.trim(),
        'email': email.trim().toLowerCase(),
        'password_hash': passwordHash,
        'created_at': now,
        'updated_at': now,
      });
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) {
        throw const DuplicateEmailException();
      }
      rethrow;
    }

    return id;
  }

  // The password hash is only returned when includeHash is true
  // (needed by the login check, never by the UI).
  Future<Map<String, dynamic>?> getUserByEmail(
    String email, {
    bool includeHash = false,
  }) async {
    final db = await database;

    final result = await db.query(
      'users',
      where: 'email = ?',
      whereArgs: [email.trim().toLowerCase()],
      limit: 1,
    );

    if (result.isEmpty) return null;

    return _formatUser(result.first, includeHash: includeHash);
  }

  Future<Map<String, dynamic>?> getUserById(String userId) async {
    final db = await database;

    final result = await db.query(
      'users',
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );

    if (result.isEmpty) return null;

    return _formatUser(result.first);
  }

  Map<String, dynamic> _formatUser(
    Map<String, dynamic> row, {
    bool includeHash = false,
  }) {
    return {
      'uid': row['id'],
      'id': row['id'],
      'name': row['name'],
      'email': row['email'],
      if (includeHash) 'passwordHash': row['password_hash'],
      'createdAt': row['created_at'],
      'updatedAt': row['updated_at'],
    };
  }

  Future<Map<String, dynamic>?> getProfile(String uid) => getUserById(uid);

  Future<void> updateProfile(
    String uid,
    Map<String, dynamic> data,
  ) async {
    final db = await database;
    final values = <String, dynamic>{};

    if (data.containsKey('name')) {
      values['name'] = data['name'].toString().trim();
    }

    if (data.containsKey('email')) {
      values['email'] =
          data['email'].toString().trim().toLowerCase();
    }

    if (values.isEmpty) return;

    values['updated_at'] = _now();

    try {
      await db.update(
        'users',
        values,
        where: 'id = ?',
        whereArgs: [uid],
      );
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) {
        throw const DuplicateEmailException();
      }
      rethrow;
    }
  }

  Future<void> deleteProfile(String uid) async {
    final db = await database;
    await db.delete('users', where: 'id = ?', whereArgs: [uid]);
  }

  // ====================================================
  // CHILD METHODS
  // ====================================================

  Future<String> addChild(
    String ownerId,
    Map<String, dynamic> childData,
  ) async {
    final db = await database;
    final id = _newId();

    await db.insert('growth_children', {
      'id': id,
      'user_id': ownerId,
      'name': childData['name'] ?? '',
      'birth': childData['birth']?.toString(),
      'sex': childData['sex']?.toString(),
      'food_allergies': childData['foodAllergies'] == null
          ? null
          : jsonEncode(childData['foodAllergies']),
      'nutrition_plans': childData['nutritionPlans'] == null
          ? null
          : jsonEncode(childData['nutritionPlans']),
      'created_at': _now(),
    });

    return id;
  }

  Future<List<Map<String, dynamic>>> getChildren(String ownerId) async {
    final db = await database;

    final results = await db.query(
      'growth_children',
      where: 'user_id = ?',
      whereArgs: [ownerId],
      orderBy: 'created_at ASC',
    );

    return results.map((row) {
      return <String, dynamic>{
        'id': row['id'],
        'name': row['name'],
        'birth': row['birth'],
        'sex': row['sex'],
        'foodAllergies': _decodeList(row['food_allergies']),
        'nutritionPlans': _decodeList(row['nutrition_plans']),
        'createdAt': row['created_at'],
      };
    }).toList();
  }

  Future<void> updateChild(
    String ownerId,
    String childId,
    Map<String, dynamic> childData,
  ) async {
    final db = await database;
    final values = <String, dynamic>{};

    if (childData.containsKey('name')) values['name'] = childData['name'];

    if (childData.containsKey('birth')) {
      values['birth'] = childData['birth']?.toString();
    }

    if (childData.containsKey('sex')) {
      values['sex'] = childData['sex']?.toString();
    }

    if (childData.containsKey('foodAllergies')) {
      values['food_allergies'] = childData['foodAllergies'] == null
          ? null
          : jsonEncode(childData['foodAllergies']);
    }

    if (childData.containsKey('nutritionPlans')) {
      values['nutrition_plans'] = childData['nutritionPlans'] == null
          ? null
          : jsonEncode(childData['nutritionPlans']);
    }

    if (values.isEmpty) return;

    await db.update(
      'growth_children',
      values,
      where: 'id = ? AND user_id = ?',
      whereArgs: [childId, ownerId],
    );
  }

  // Measurements and nutrition records are removed by ON DELETE CASCADE.
  Future<void> deleteChild(String ownerId, String childId) async {
    final db = await database;

    await db.delete(
      'growth_children',
      where: 'id = ? AND user_id = ?',
      whereArgs: [childId, ownerId],
    );
  }

  // Confirm that the child belongs to the logged-in account.
  Future<bool> _ownsChild(Database db, String ownerId, String childId) async {
    final result = await db.query(
      'growth_children',
      columns: ['id'],
      where: 'id = ? AND user_id = ?',
      whereArgs: [childId, ownerId],
      limit: 1,
    );

    return result.isNotEmpty;
  }

  Future<void> _requireOwnership(
    Database db,
    String ownerId,
    String childId,
  ) async {
    if (!await _ownsChild(db, ownerId, childId)) {
      throw Exception('Child does not belong to this account.');
    }
  }

  // ====================================================
  // MEASUREMENT METHODS
  // ====================================================

  Future<String> addMeasurement(
    String ownerId,
    String childId,
    Map<String, dynamic> measurementData,
  ) async {
    final db = await database;
    await _requireOwnership(db, ownerId, childId);

    final id = _newId();

    await db.insert('growth_measurements', {
      'id': id,
      'child_id': childId,
      'date': measurementData['date']?.toString() ?? _now(),
      'height': _toDouble(measurementData['height']),
      'weight': _toDouble(measurementData['weight']),
      'method': measurementData['method']?.toString(),
      'created_at': _now(),
    });

    return id;
  }

  // Newest first. When two records share a date, the one saved last wins.
  Future<List<Map<String, dynamic>>> getMeasurements(
    String ownerId,
    String childId,
  ) async {
    final db = await database;

    if (!await _ownsChild(db, ownerId, childId)) return [];

    final results = await db.query(
      'growth_measurements',
      where: 'child_id = ?',
      whereArgs: [childId],
      orderBy: 'date DESC, created_at DESC',
    );

    return results.map((row) {
      return <String, dynamic>{
        'id': row['id'],
        'date': row['date'],
        'height': row['height'],
        'weight': row['weight'],
        'method': row['method'],
        'createdAt': row['created_at'],
      };
    }).toList();
  }

  Future<void> updateMeasurement(
    String ownerId,
    String childId,
    String measurementId,
    Map<String, dynamic> measurementData,
  ) async {
    final db = await database;
    await _requireOwnership(db, ownerId, childId);

    final values = <String, dynamic>{};

    if (measurementData.containsKey('date')) {
      values['date'] = measurementData['date']?.toString();
    }
    if (measurementData.containsKey('height')) {
      values['height'] = _toDouble(measurementData['height']);
    }
    if (measurementData.containsKey('weight')) {
      values['weight'] = _toDouble(measurementData['weight']);
    }
    if (measurementData.containsKey('method')) {
      values['method'] = measurementData['method']?.toString();
    }

    if (values.isEmpty) return;

    await db.update(
      'growth_measurements',
      values,
      where: 'id = ? AND child_id = ?',
      whereArgs: [measurementId, childId],
    );
  }

  Future<void> deleteMeasurement(
    String ownerId,
    String childId,
    String measurementId,
  ) async {
    final db = await database;
    await _requireOwnership(db, ownerId, childId);

    await db.delete(
      'growth_measurements',
      where: 'id = ? AND child_id = ?',
      whereArgs: [measurementId, childId],
    );
  }

  // ====================================================
  // NUTRITION METHODS
  // ====================================================

  // Returns { mealId: { 'fraction': double?, 'nutrition': Map } }.
  Future<Map<String, Map<String, dynamic>>> getIntake(
    String ownerId,
    String childId,
    String day,
  ) async {
    final db = await database;

    if (!await _ownsChild(db, ownerId, childId)) return {};

    final rows = await db.query(
      'nutrition_intake',
      where: 'child_id = ? AND day = ?',
      whereArgs: [childId, day],
    );

    return {
      for (final row in rows)
        row['meal_id'].toString(): <String, dynamic>{
          'fraction': _toDouble(row['fraction']),
          'nutrition': _decodeMap(row['nutrition']),
        },
    };
  }

  Future<void> saveIntake(
    String ownerId,
    String childId,
    String day,
    String mealId,
    double fraction,
    Map<String, double?> nutrition,
  ) async {
    final db = await database;
    await _requireOwnership(db, ownerId, childId);

    await db.insert('nutrition_intake', {
      'child_id': childId,
      'day': day,
      'meal_id': mealId,
      'fraction': fraction,
      'nutrition': jsonEncode(nutrition),
      'updated_at': _now(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Map<String, int?>> getDrinks(
    String ownerId,
    String childId,
    String day,
  ) async {
    final db = await database;

    if (!await _ownsChild(db, ownerId, childId)) return {};

    final rows = await db.query(
      'nutrition_days',
      where: 'child_id = ? AND day = ?',
      whereArgs: [childId, day],
      limit: 1,
    );

    if (rows.isEmpty) return {};

    return {
      'waterMl': rows.first['water_ml'] as int?,
      'milkMl': rows.first['milk_ml'] as int?,
    };
  }

  Future<void> saveDrinks(
    String ownerId,
    String childId,
    String day,
    int waterMl,
    int milkMl,
  ) async {
    final db = await database;
    await _requireOwnership(db, ownerId, childId);

    await db.insert('nutrition_days', {
      'child_id': childId,
      'day': day,
      'water_ml': waterMl,
      'milk_ml': milkMl,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ====================================================
  // SHARED RECIPE METHODS
  // ====================================================

  // Imports assets/data/recipes.json on every start. Existing recipes are
  // updated in place (never replaced), so favourites are never lost.
  Future<void> importRecipes() async {
    final db = await database;

    final jsonString = await rootBundle.loadString('assets/recipes.json');
    final decoded = jsonDecode(jsonString);

    if (decoded is! List) return;

    final batch = db.batch();

    for (final item in decoded) {
      if (item is! Map) continue;

      final recipe = Map<String, dynamic>.from(item);
      final id = recipe['id']?.toString().trim() ?? '';

      if (id.isEmpty) continue;

      final name = recipe['name']?.toString() ?? '';
      final data = jsonEncode(recipe);

      batch.insert(
        'recipes',
        {'id': id, 'name': name, 'recipe_data': data},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      batch.update(
        'recipes',
        {'name': name, 'recipe_data': data},
        where: 'id = ?',
        whereArgs: [id],
      );
    }

    await batch.commit(noResult: true);
  }

  // Raw rows: id, name and recipe_data (JSON text). Recipe.fromDatabase
  // decodes recipe_data.
  Future<List<Map<String, dynamic>>> getRecipes() async {
    final db = await database;

    return db.query('recipes', orderBy: 'CAST(id AS INTEGER) ASC');
  }

  // ====================================================
  // FAVOURITE METHODS
  // ====================================================

  Future<Set<String>> getFavourites(String ownerId) async {
    final db = await database;

    final results = await db.query(
      'favourites',
      columns: ['recipe_id'],
      where: 'user_id = ?',
      whereArgs: [ownerId],
    );

    return results.map((row) => row['recipe_id'].toString()).toSet();
  }

  Future<void> addFavourite(String ownerId, String recipeId) async {
    final db = await database;

    await db.insert('favourites', {
      'user_id': ownerId,
      'recipe_id': recipeId,
      'created_at': _now(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<void> removeFavourite(String ownerId, String recipeId) async {
    final db = await database;

    await db.delete(
      'favourites',
      where: 'user_id = ? AND recipe_id = ?',
      whereArgs: [ownerId, recipeId],
    );
  }

  // ====================================================
  // CLOSE DATABASE
  // ====================================================

  Future<void> close() async {
    final pending = _opening;
    _opening = null;

    if (pending != null) {
      final db = await pending;
      await db.close();
    }
  }
}

// ======================================================
// GROWTH REPOSITORY
// ======================================================

class GrowthRepository {
  GrowthRepository();

  final DatabaseHelper _db = DatabaseHelper.instance;

  Future<List<Map<String, dynamic>>> children(String ownerId) {
    return _db.getChildren(ownerId);
  }

  Future<List<Map<String, dynamic>>> measurements(
    String ownerId,
    String childId,
  ) {
    return _db.getMeasurements(ownerId, childId);
  }

  Future<String> addChild(String ownerId, Map<String, dynamic> data) {
    return _db.addChild(ownerId, data);
  }

  Future<void> updateChild(
    String ownerId,
    String childId,
    Map<String, dynamic> data,
  ) {
    return _db.updateChild(ownerId, childId, data);
  }

  Future<void> deleteChild(String ownerId, String childId) {
    return _db.deleteChild(ownerId, childId);
  }

  Future<String> addMeasurement(
    String ownerId,
    String childId,
    Map<String, dynamic> data,
  ) {
    return _db.addMeasurement(ownerId, childId, data);
  }

  Future<void> updateMeasurement(
    String ownerId,
    String childId,
    String measurementId,
    Map<String, dynamic> data,
  ) {
    return _db.updateMeasurement(ownerId, childId, measurementId, data);
  }

  Future<void> deleteMeasurement(
    String ownerId,
    String childId,
    String measurementId,
  ) {
    return _db.deleteMeasurement(ownerId, childId, measurementId);
  }

  Future<String?> profileName(String ownerId) async {
    final profile = await _db.getProfile(ownerId);
    return profile?['name']?.toString();
  }
}
