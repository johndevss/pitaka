import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:pitaka/features/account/data/account_dao.dart';
import 'package:pitaka/features/account/data/account_group_dao.dart';
import 'package:pitaka/core/database/database_helper.dart';
import 'package:pitaka/features/transaction/data/transaction_dao.dart';
import 'package:pitaka/features/account/models/account.dart';
import 'package:pitaka/features/account/models/account_interest_config.dart';
import 'package:pitaka/features/transaction/models/transaction_model.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final db = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: DatabaseHelper.onCreate,
      ),
    );
    DatabaseHelper.setDatabaseForTesting(db);
  });

  setUp(() async {
    final db = await DatabaseHelper.initDb();
    await db.delete('transactions');
    await db.delete('accounts');
  });

  final dao = AccountDao();
  final txDao = TransactionDao();

  Account buildAccount({String name = 'Test GCash', double balance = 1000.0}) {
    return Account(
      name: name,
      accountType: 'e-wallet',
      institutionId: 'gcash',
      initialBalance: balance,
      currency: 'PHP',
      createdAt: DateTime(2026, 1, 1),
    );
  }

  test('insertAccount then getAccountById returns the same account', () async {
    final id = await dao.insertAccount(buildAccount());
    final result = await dao.getAccountById(id);

    expect(result, isNotNull);
    expect(result!.name, equals('Test GCash'));
    expect(result.balance, equals(1000.0));
    expect(result.groupId, isNotNull);
  });

  test('account can be assigned to a user-created group', () async {
    final groupDao = AccountGroupDao();
    final groupId = await groupDao.createGroup('DAO Test Group');

    final accountId = await dao.insertAccount(
      buildAccount().copyWith(groupId: groupId),
    );
    final result = await dao.getAccountById(accountId);

    expect(result!.groupId, groupId);
  });

  test(
    'account without a selected group uses the configured default',
    () async {
      final groupDao = AccountGroupDao();
      final groups = await groupDao.getAllGroups();
      final originalDefault = groups.firstWhere((group) => group.isDefault);
      final chosenDefault = await groupDao.createGroup('Fallback Test Group');
      await groupDao.setDefaultGroup(chosenDefault);

      final accountId = await dao.insertAccount(buildAccount());
      final account = await dao.getAccountById(accountId);

      expect(account!.groupId, chosenDefault);
      await groupDao.setDefaultGroup(originalDefault.id!);
    },
  );
  test('getAllAccounts returns accounts ordered by created_at DESC', () async {
    await dao.insertAccount(
      buildAccount(name: 'Older').copyWith(createdAt: DateTime(2026, 1, 1)),
    );
    await dao.insertAccount(
      buildAccount(name: 'Newer').copyWith(createdAt: DateTime(2026, 6, 1)),
    );

    final all = await dao.getAllAccounts();

    expect(all.length, equals(2));
    expect(all.first.name, equals('Newer'));
  });

  test('updateAccount persists field changes', () async {
    final id = await dao.insertAccount(buildAccount());
    final original = await dao.getAccountById(id);

    final updated = original!.copyWith(name: 'Renamed Wallet');
    await dao.updateAccount(updated);

    final result = await dao.getAccountById(id);
    expect(result!.name, equals('Renamed Wallet'));
  });

  test('deleteAccount removes the account', () async {
    final id = await dao.insertAccount(buildAccount());
    await dao.deleteAccount(id);

    final result = await dao.getAccountById(id);
    expect(result, isNull);
  });

  group('getCurrentBalance', () {
    test('equals starting balance when there are no transactions', () async {
      final id = await dao.insertAccount(buildAccount(balance: 500.0));

      final balance = await dao.getCurrentBalance(id);

      expect(balance, equals(500.0));
    });

    test('sums correctly with multiple transactions', () async {
      final id = await dao.insertAccount(buildAccount(balance: 500.0));

      await txDao.insertTransaction(
        TransactionModel(
          accountId: id,
          amount: -250.50,
          category: 'Food',
          createdAt: DateTime(2026, 1, 2),
        ),
      );
      await txDao.insertTransaction(
        TransactionModel(
          accountId: id,
          amount: 1000.0,
          category: 'Salary',
          createdAt: DateTime(2026, 1, 3),
        ),
      );

      final balance = await dao.getCurrentBalance(id);

      // 500 (starting) - 250.50 + 1000 = 1249.50
      expect(balance, equals(1249.50));
    });

    test('returns 0.0 for a non-existent account', () async {
      final balance = await dao.getCurrentBalance(9999);
      expect(balance, equals(0.0));
    });
  });

  group('getTotalEquityByCurrency', () {
    test(
      'groups total balances by currency accurately in single query',
      () async {
        final id1 = await dao.insertAccount(
          buildAccount(balance: 1000.0).copyWith(currency: 'PHP'),
        );
        await dao.insertAccount(
          buildAccount(balance: 50.0).copyWith(currency: 'USD'),
        );

        await txDao.insertTransaction(
          TransactionModel(
            accountId: id1,
            amount: 500.0,
            category: 'Income',
            createdAt: DateTime(2026, 1, 2),
          ),
        );

        final totals = await dao.getTotalEquityByCurrency();

        expect(totals['PHP'], equals(1500.0));
        expect(totals['USD'], equals(50.0));
      },
    );
  });

  test(
    'insertAccountWithConfig saves account and interest config atomically',
    () async {
      final account = Account(
        name: 'MariBank Savings',
        institutionId: 'maribank',
        accountType: 'bank',
        initialBalance: 5000.0,
        currency: 'PHP',
        createdAt: DateTime(2026, 1, 1),
      );

      final config = AccountInterestConfig(
        accountId: 0, // Assigned inside transaction
        interestRate: 0.045,
        calcMode: 'daily_accrue',
      );

      final id = await dao.insertAccountWithConfig(account, config);

      final fetched = await dao.getAccountById(id);
      expect(fetched, isNotNull);
      expect(fetched!.name, equals('MariBank Savings'));
      expect(fetched.interestRate, equals(0.045));
      expect(fetched.calcMode, equals('daily_accrue'));
    },
  );
}
