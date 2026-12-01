import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pitaka/features/account/controllers/account_group_providers.dart';
import 'package:pitaka/features/account/models/account_group.dart';

class AccountGroupsScreen extends ConsumerWidget {
  const AccountGroupsScreen({super.key});

  Future<void> _showGroupDialog(
    BuildContext context,
    WidgetRef ref, {
    AccountGroup? group,
  }) async {
    final controller = TextEditingController(text: group?.name ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(group == null ? 'Create group' : 'Rename group'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          maxLength: 32,
          decoration: const InputDecoration(labelText: 'Group name'),
          onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(group == null ? 'Create' : 'Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty || !context.mounted) return;

    try {
      final groupsController = ref.read(accountGroupsControllerProvider);
      if (group == null) {
        await groupsController.createGroup(name);
      } else {
        await groupsController.renameGroup(group.id!, name);
      }
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not save group: $error')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(accountGroupsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Account Groups'),
        actions: [
          IconButton(
            tooltip: 'Create group',
            icon: const Icon(Icons.add),
            onPressed: () => _showGroupDialog(context, ref),
          ),
        ],
      ),
      body: groupsAsync.when(
        data: (groups) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Text(
              'Organize your accounts into groups. New accounts without a group selection use the default.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            for (final group in groups)
              Card(
                child: ListTile(
                  leading: Icon(
                    group.isDefault
                        ? Icons.star_rounded
                        : Icons.folder_outlined,
                    color: group.isDefault
                        ? Theme.of(context).colorScheme.primary
                        : null,
                  ),
                  title: Text(group.name),
                  subtitle: group.isDefault
                      ? const Text('Default for new accounts')
                      : null,
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) async {
                      try {
                        final controller = ref.read(
                          accountGroupsControllerProvider,
                        );
                        if (action == 'rename') {
                          await _showGroupDialog(context, ref, group: group);
                        } else if (action == 'default') {
                          await controller.setDefaultGroup(group.id!);
                        }
                      } catch (error) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Could not update group: $error'),
                          ),
                        );
                      }
                    },
                    itemBuilder: (context) => [
                      if (!group.isDefault)
                        const PopupMenuItem(
                          value: 'default',
                          child: Text('Set as default'),
                        ),
                      const PopupMenuItem(
                        value: 'rename',
                        child: Text('Rename'),
                      ),
                    ],
                  ),
                  onTap: group.isDefault
                      ? null
                      : () async {
                          try {
                            await ref
                                .read(accountGroupsControllerProvider)
                                .setDefaultGroup(group.id!);
                          } catch (error) {
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Could not update default group: $error',
                                ),
                              ),
                            );
                          }
                        },
                ),
              ),
          ],
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) =>
            Center(child: Text('Could not load groups: $error')),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showGroupDialog(context, ref),
        icon: const Icon(Icons.create_new_folder_outlined),
        label: const Text('New group'),
      ),
    );
  }
}
