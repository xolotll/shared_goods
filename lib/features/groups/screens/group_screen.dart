import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/widgets/common_widgets.dart';
import '../../../domain/models/group.dart';
import '../../categories/screens/categories_tab.dart';
import '../../products/screens/products_tab.dart';
import 'group_members_tab.dart';
import 'group_settings_tab.dart';
import '../providers.dart';

/// Экран группы: 4 вкладки.
class GroupScreen extends ConsumerStatefulWidget {
  const GroupScreen({super.key, required this.groupId});

  final String groupId;

  @override
  ConsumerState<GroupScreen> createState() => _GroupScreenState();
}

class _GroupScreenState extends ConsumerState<GroupScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final groupAsync = ref.watch(groupProvider(widget.groupId));

    return groupAsync.maybeWhen(
      data: (group) => group == null
          ? Scaffold(
              appBar: AppBar(),
              body: const Center(child: Text('Группа недоступна')),
            )
          : _buildScaffold(context, group),
      orElse: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
    );
  }

  Widget _buildScaffold(BuildContext context, Group group) {
    return Scaffold(
      appBar: AppBar(
        // Длинные названия групп не переносятся (перенос переполняет
        // AppBar по вертикали), а обрезаются многоточием.
        title: Text(group.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          _MembersPreview(groupId: group.id),
          const SizedBox(width: 4),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          ProductsTab(groupId: group.id),
          CategoriesTab(groupId: group.id),
          GroupMembersTab(groupId: group.id),
          GroupSettingsTab(groupId: group.id),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2_rounded),
            label: 'Товары',
          ),
          NavigationDestination(
            icon: Icon(Icons.category_outlined),
            selectedIcon: Icon(Icons.category_rounded),
            label: 'Категории',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline_rounded),
            selectedIcon: Icon(Icons.people_rounded),
            label: 'Участники',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_rounded),
            label: 'Настройки',
          ),
        ],
      ),
    );
  }
}

/// Превью аватаров участников в AppBar.
class _MembersPreview extends ConsumerWidget {
  const _MembersPreview({required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.watch(membersProvider(groupId)).value ?? [];
    const visible = 3;
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Center(
        child: SizedBox(
          height: 32,
          width:
              32 + (members.length > visible ? visible : members.length) * 18.0,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final (i, member) in members.indexed.take(visible))
                Positioned(
                  left: i * 18.0,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Theme.of(context).colorScheme.surface,
                        width: 2,
                      ),
                    ),
                    child: UserAvatar(user: member, size: 28),
                  ),
                ),
              if (members.length > visible)
                Positioned(
                  left: visible * 18.0,
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      border: Border.all(
                        color: Theme.of(context).colorScheme.surface,
                        width: 2,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '+${members.length - visible}',
                      style: const TextStyle(fontSize: 10),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
