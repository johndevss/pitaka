// test/unit/database/database_helper_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:pitaka/core/database/database_helper.dart';

void main() {
  late Database db;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
          await db.rawQuery('PRAGMA journal_mode = WAL');
        },
        onCreate: DatabaseHelper.onCreate,
      ),
    );
    DatabaseHelper.setDatabaseForTesting(db);
  });

  tearDown(() async {
    await db.close();
    DatabaseHelper.setDatabaseForTesting(null);
  });

  group('DatabaseHelper v1 Schema Tests', () {
    test('creates all required v1 tables', () async {
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
      );
      final tableNames = tables.map((t) => t['name'] as String).toSet();

      expect(tableNames, contains('institutions'));
      expect(tableNames, contains('account_groups'));
      expect(tableNames, contains('accounts'));
      expect(tableNames, contains('account_interest_configs'));
      expect(tableNames, contains('categories'));
      expect(tableNames, contains('transactions'));
      expect(tableNames, contains('interest_ledger'));
      expect(tableNames, contains('budgets'));
      expect(tableNames, contains('daily_account_snapshots'));
    });

    test('seeds default institutions on database creation', () async {
      final institutions = await db.query('institutions');
      expect(institutions, isNotEmpty);
      expect(institutions.any((i) => i['id'] == 'maribank'), isTrue);
      expect(institutions.any((i) => i['id'] == 'seabank'), isFalse);
      expect(institutions.any((i) => i['id'] == 'gotyme'), isTrue);
      expect(institutions.any((i) => i['id'] == 'gcash'), isTrue);
    });

    test('seeds default account groups with Wallets as the default', () async {
      final groups = await db.query('account_groups', orderBy: 'id ASC');

      expect(groups.map((group) => group['name']), [
        'Wallets',
        'Bank Accounts',
        'Credit Cards',
        'Other',
      ]);
      expect(groups.where((group) => group['is_default'] == 1), hasLength(1));
      expect(groups.first['is_default'], 1);
    });

    test('seeds default categories including system Interest Income', () async {
      final categories = await db.query('categories');
      expect(categories, isNotEmpty);
      expect(categories.any((c) => c['name'] == 'Food'), isTrue);
      expect(
        categories.any(
          (c) => c['name'] == 'Interest Income' && c['is_system'] == 1,
        ),
        isTrue,
      );
    });

    test('creates all SQL analytics views', () async {
      final views = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='view'",
      );
      final viewNames = views.map((v) => v['name'] as String).toSet();

      expect(viewNames, contains('v_daily_analytics'));
      expect(viewNames, contains('v_weekly_analytics'));
      expect(viewNames, contains('v_monthly_category_analytics'));
    });

    test(
      'trigger automatically maintains daily_account_snapshots on transaction insert',
      () async {
        // 1. Create account
        final accountId = await db.insert('accounts', {
          'name': 'Test Savings',
          'institution_id': 'maribank',
          'account_type': 'bank',
          'initial_balance': 1000.0,
          'currency': 'PHP',
          'created_at': '2026-08-23T10:00:00Z',
        });

        // 2. Insert transaction
        await db.insert('transactions', {
          'account_id': accountId,
          'type': 'expense',
          'amount': -200.0,
          'transaction_date': '2026-08-23T12:00:00Z',
        });

        // 3. Verify snapshot trigger calculated 1000 - 200 = 800
        final snapshots = await db.query(
          'daily_account_snapshots',
          where: 'account_id = ? AND snapshot_date = ?',
          whereArgs: [accountId, '2026-08-23'],
        );

        expect(snapshots, hasLength(1));
        expect(snapshots.first['ending_balance'], equals(800.0));
      },
    );

    test('analytics views query cleanly', () async {
      final dailyRes = await db.query('v_daily_analytics');
      expect(dailyRes, isNotNull);

      final weeklyRes = await db.query('v_weekly_analytics');
      expect(weeklyRes, isNotNull);

      final categoryRes = await db.query('v_monthly_category_analytics');
      expect(categoryRes, isNotNull);
    });
  });

  group('DatabaseHelper Migration Tests', () {
    test(
      'v3 migration seeds groups and assigns every legacy account',
      () async {
        final legacyDb = await databaseFactory.openDatabase(
          inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: 3,
            singleInstance: false,
            onConfigure: (db) async {
              await db.execute('PRAGMA foreign_keys = ON');
            },
            onCreate: (db, version) async {
              await db.execute('''
              CREATE TABLE accounts (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_type TEXT,
                type TEXT
              )
            ''');
              for (final type in [
                'e-wallet',
                'cash',
                'bank',
                'credit',
                'investment',
                'unrecognized',
              ]) {
                await db.insert('accounts', {'account_type': type});
              }
              await db.insert('accounts', {'account_type': '', 'type': 'cash'});
              await db.insert('accounts', {'account_type': '', 'type': null});
            },
          ),
        );

        try {
          await DatabaseHelper.onUpgrade(legacyDb, 3, 4);
          final rows = await legacyDb.rawQuery('''
          SELECT a.account_type, g.name AS group_name
          FROM accounts a
          JOIN account_groups g ON a.group_id = g.id
          ORDER BY a.id
        ''');

          expect(rows, hasLength(8));
          expect(rows[0]['group_name'], 'Wallets');
          expect(rows[1]['group_name'], 'Wallets');
          expect(rows[2]['group_name'], 'Bank Accounts');
          expect(rows[3]['group_name'], 'Credit Cards');
          expect(rows[4]['group_name'], 'Other');
          expect(rows[5]['group_name'], 'Other');
          expect(rows[6]['group_name'], 'Wallets');
          expect(rows[7]['group_name'], 'Other');
          expect(
            (await legacyDb.query(
              'account_groups',
              where: 'is_default = 1',
            )).single['name'],
            'Wallets',
          );
        } finally {
          await legacyDb.close();
        }
      },
    );

    test('v1 migration rebrands SeaBank accounts as MariBank', () async {
      await db.insert('institutions', {
        'id': 'seabank',
        'name': 'SeaBank',
        'type': 'bank',
        'icon_key': 'seabank',
        'default_currency': 'PHP',
        'has_interest': 1,
      });

      final accountId = await db.insert('accounts', {
        'name': 'My Savings',
        'institution_id': 'seabank',
        'provider': 'SeaBank',
        'account_type': 'bank',
        'initial_balance': 5000.0,
        'currency': 'PHP',
        'icon_key': 'seabank',
      });

      await DatabaseHelper.onUpgrade(db, 1, 2);

      final account = await db.query(
        'accounts',
        where: 'id = ?',
        whereArgs: [accountId],
      );

      expect(account, hasLength(1));
      expect(account.first['institution_id'], 'maribank');
      expect(account.first['provider'], 'MariBank');
      expect(account.first['icon_key'], 'maribank');
      expect(account.first['initial_balance'], 5000.0);

      final legacyInstitution = await db.query(
        'institutions',
        where: 'id = ?',
        whereArgs: ['seabank'],
      );
      expect(legacyInstitution, isEmpty);
    });
  });
}
