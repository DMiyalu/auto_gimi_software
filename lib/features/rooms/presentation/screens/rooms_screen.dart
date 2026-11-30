import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../establishment/presentation/providers/establishment_providers.dart';
import '../../../primary_module/config/business_module_config.dart';
import '../../../primary_module/widgets/module_fab.dart';
import '../../../shell/presentation/widgets/primary_scaffold.dart';
import '../../domain/entities/room_category_entity.dart';
import '../../domain/entities/room_entity.dart';
import '../providers/room_providers.dart';

class RoomsScreen extends ConsumerWidget {
  const RoomsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canManageCatalog = ref.watch(canManageCatalogProvider);
    final roomsAsync = ref.watch(roomsProvider);
    final hasRooms = roomsAsync.valueOrNull?.isNotEmpty ?? false;
    final categories = ref.watch(roomCategoriesProvider).valueOrNull ?? [];

    final fab = canManageCatalog
        ? ModuleFab(
            color: AppColors.zuriRed,
            actions: const [
              FabActionConfig(
                label: 'Ajouter une chambre',
                icon: Icons.bed_outlined,
                route: Routes.roomNew,
              ),
              FabActionConfig(
                label: 'Ajouter une catégorie',
                icon: Icons.sell_outlined,
                route: Routes.roomCategoryNew,
              ),
            ],
          )
        : null;

    return PrimaryScaffold(
      floatingActionButton: fab,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: TextField(
              onChanged: (value) =>
                  ref.read(roomSearchQueryProvider.notifier).state = value,
              decoration: InputDecoration(
                hintText: 'Rechercher une chambre ou une catégorie…',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: Color(0xFFE6E8EF)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: Color(0xFFE6E8EF)),
                ),
              ),
            ),
          ),
          if (categories.isNotEmpty) ...[
            const SizedBox(height: 12),
            _RoomCategoriesStrip(categories: categories),
          ],
          if (hasRooms) ...[
            const SizedBox(height: 12),
            const _RoomStatusFilters(),
            const SizedBox(height: 12),
          ],
          const Expanded(child: _RoomsListView()),
        ],
      ),
    );
  }
}

class _RoomCategoriesStrip extends StatelessWidget {
  const _RoomCategoriesStrip({required this.categories});

  final List<RoomCategoryEntity> categories;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        itemCount: categories.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final category = categories[index];
          return ActionChip(
            avatar: const Icon(Icons.sell_outlined, size: 16),
            label: Text(category.name),
            onPressed: () =>
                context.push(Routes.roomCategoryEditPath(category.id)),
          );
        },
      ),
    );
  }
}

class _RoomStatusFilters extends ConsumerWidget {
  const _RoomStatusFilters();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(roomStatusFilterProvider);
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        children: [
          _FilterChip(
            label: 'Toutes',
            selected: selected == null,
            onTap: () =>
                ref.read(roomStatusFilterProvider.notifier).state = null,
          ),
          for (final status in RoomStatus.values)
            _FilterChip(
              label: status.label,
              selected: selected == status,
              onTap: () =>
                  ref.read(roomStatusFilterProvider.notifier).state = status,
            ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        selectedColor: AppColors.zuriRed.withValues(alpha: 0.12),
        checkmarkColor: AppColors.zuriRed,
        labelStyle: TextStyle(
          color: selected ? AppColors.zuriRed : const Color(0xFF707792),
          fontWeight: FontWeight.w800,
        ),
        onSelected: (_) => onTap(),
      ),
    );
  }
}

class _RoomsListView extends ConsumerWidget {
  const _RoomsListView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roomsAsync = ref.watch(roomsProvider);
    final canManage = ref.watch(canManageCatalogProvider);

    return roomsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text(error.toString())),
      data: (rooms) {
        if (rooms.isEmpty) {
          return const _EmptyRoomsState();
        }
        final filtered = ref.watch(filteredRoomsProvider);
        if (filtered.isEmpty) {
          return const Center(child: Text('Aucune chambre ne correspond.'));
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 120),
          itemCount: filtered.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            if (index == 0) {
              return Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Chambres',
                      style: TextStyle(
                        color: AppColors.zuriNavy,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    '${filtered.length} chambre${filtered.length > 1 ? 's' : ''}',
                    style: const TextStyle(
                      color: Color(0xFF8A90A5),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              );
            }
            return _RoomCard(room: filtered[index - 1], canManage: canManage);
          },
        );
      },
    );
  }
}

class _RoomCard extends StatelessWidget {
  const _RoomCard({required this.room, required this.canManage});

  final RoomEntity room;
  final bool canManage;

  @override
  Widget build(BuildContext context) {
    final color = switch (room.status) {
      RoomStatus.free => const Color(0xFF16A34A),
      RoomStatus.occupied => AppColors.zuriRed,
      RoomStatus.reserved => AppColors.zuriMagenta,
    };
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE6E8EF)),
      ),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(Icons.bed_outlined, color: color),
        ),
        title: Text(
          room.name,
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        subtitle: Text(room.categoryName ?? 'Sans catégorie'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                room.status.label,
                style: TextStyle(color: color, fontWeight: FontWeight.w900),
              ),
            ),
            if (canManage)
              IconButton(
                tooltip: 'Modifier',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => context.push(Routes.roomEditPath(room.id)),
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyRoomsState extends StatelessWidget {
  const _EmptyRoomsState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 38,
              backgroundColor: AppColors.zuriRed.withValues(alpha: 0.10),
              child: const Icon(
                Icons.bed_outlined,
                color: AppColors.zuriRed,
                size: 38,
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Ajoutez vos premières chambres',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            const Text(
              'Suivez leurs statuts : libre, occupée ou réservée.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF707792)),
            ),
          ],
        ),
      ),
    );
  }
}
