import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pitaka/features/account/data/account_group_dao.dart';
import 'package:pitaka/features/account/models/account_group.dart';
import 'package:pitaka/features/account/controllers/account_providers.dart';

final accountGroupDaoProvider = Provider<AccountGroupDao>((ref) {
  return AccountGroupDao();
});

final accountGroupsProvider = FutureProvider<List<AccountGroup>>((ref) {
  return ref.watch(accountGroupDaoProvider).getAllGroups();
});

final defaultAccountGroupIdProvider = FutureProvider<int?>((ref) async {
  final groups = await ref.watch(accountGroupsProvider.future);
  for (final group in groups) {
    if (group.isDefault) return group.id;
  }
  return groups.isEmpty ? null : groups.first.id;
});

class AccountGroupsController {
  AccountGroupsController(this.ref);

  final Ref ref;

  Future<void> createGroup(String name) async {
    await ref.read(accountGroupDaoProvider).createGroup(name);
    _refresh();
  }

  Future<void> renameGroup(int id, String name) async {
    await ref.read(accountGroupDaoProvider).renameGroup(id, name);
    _refresh();
  }

  Future<void> setDefaultGroup(int id) async {
    await ref.read(accountGroupDaoProvider).setDefaultGroup(id);
    _refresh();
  }

  void _refresh() {
    ref.invalidate(accountGroupsProvider);
    ref.invalidate(defaultAccountGroupIdProvider);
    ref.invalidate(accountsProvider);
  }
}

final accountGroupsControllerProvider = Provider<AccountGroupsController>((
  ref,
) {
  return AccountGroupsController(ref);
});
