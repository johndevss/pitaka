import 'package:sqflite/sqflite.dart';
import 'package:pitaka/core/database/database_helper.dart';
import 'package:pitaka/features/account/models/account_group.dart';

class AccountGroupDao {
  Future<List<AccountGroup>> getAllGroups() async {
    final db = await DatabaseHelper.initDb();
    final rows = await db.query('account_groups', orderBy: 'id ASC');
    return rows.map(AccountGroup.fromMap).toList();
  }

  Future<int?> getDefaultGroupId([DatabaseExecutor? executor]) async {
    final db = executor ?? await DatabaseHelper.initDb();
    final rows = await db.query(
      'account_groups',
      columns: ['id'],
      where: 'is_default = 1',
      limit: 1,
    );
    if (rows.isNotEmpty) return (rows.first['id'] as num).toInt();
    final fallback = await db.query(
      'account_groups',
      columns: ['id'],
      orderBy: 'id ASC',
      limit: 1,
    );
    return fallback.isEmpty ? null : (fallback.first['id'] as num).toInt();
  }

  Future<int> createGroup(String name) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) throw ArgumentError('Group name cannot be empty.');
    final db = await DatabaseHelper.initDb();
    return db.insert('account_groups', {'name': trimmedName});
  }

  Future<void> renameGroup(int id, String name) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) throw ArgumentError('Group name cannot be empty.');
    final db = await DatabaseHelper.initDb();
    final changed = await db.update(
      'account_groups',
      {'name': trimmedName},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (changed == 0) throw StateError('Account group no longer exists.');
  }

  Future<void> setDefaultGroup(int id) async {
    final db = await DatabaseHelper.initDb();
    await db.transaction((txn) async {
      final exists = await txn.query(
        'account_groups',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (exists.isEmpty) throw StateError('Account group no longer exists.');
      await txn.update('account_groups', {'is_default': 0});
      await txn.update(
        'account_groups',
        {'is_default': 1},
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }
}
