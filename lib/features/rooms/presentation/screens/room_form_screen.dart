import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/auth/auth_error_mapper.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../domain/entities/room_entity.dart';
import '../providers/room_providers.dart';

class RoomFormScreen extends ConsumerStatefulWidget {
  const RoomFormScreen({super.key, this.roomId});

  final String? roomId;

  @override
  ConsumerState<RoomFormScreen> createState() => _RoomFormScreenState();
}

class _RoomFormScreenState extends ConsumerState<RoomFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  String? _categoryId;
  RoomStatus _status = RoomStatus.free;
  bool _initialized = false;

  bool get _isEditing => widget.roomId != null;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _initialize(RoomEntity? room) {
    if (_initialized || room == null) return;
    _initialized = true;
    _nameController.text = room.name;
    _categoryId = room.categoryId;
    _status = room.status;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final controller = ref.read(roomControllerProvider.notifier);
    if (_isEditing) {
      await controller.updateRoom(
        id: widget.roomId!,
        categoryId: _categoryId,
        name: _nameController.text,
        status: _status,
      );
    } else {
      await controller.createRoom(
        categoryId: _categoryId,
        name: _nameController.text,
        status: _status,
      );
    }
    if (!mounted) return;
    final state = ref.read(roomControllerProvider);
    if (!state.hasError) context.pop();
  }

  Future<void> _delete() async {
    final id = widget.roomId;
    if (id == null) return;
    await ref.read(roomControllerProvider.notifier).deleteRoom(id: id);
    if (!mounted) return;
    final state = ref.read(roomControllerProvider);
    if (!state.hasError) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(roomControllerProvider);
    final categories = ref.watch(roomCategoriesProvider).valueOrNull ?? [];
    final roomAsync = _isEditing
        ? ref.watch(roomByIdProvider(widget.roomId!))
        : const AsyncValue<RoomEntity?>.data(null);

    ref.listen(roomControllerProvider, (_, next) {
      if (next.hasError && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AuthErrorMapper.message(next.error!))),
        );
      }
    });

    return roomAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (error, _) => Scaffold(body: Center(child: Text('$error'))),
      data: (room) {
        _initialize(room);
        return Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            title: Text(
              _isEditing ? 'Modifier la chambre' : 'Ajouter une chambre',
            ),
            backgroundColor: Colors.white,
            actions: [
              if (_isEditing)
                IconButton(
                  tooltip: 'Supprimer',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: state.isLoading ? null : _delete,
                ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(
                          Icons.bed_outlined,
                          size: 62,
                          color: AppColors.zuriRed,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          key: const Key('room_name_field'),
                          controller: _nameController,
                          enabled: !state.isLoading,
                          decoration: const InputDecoration(
                            labelText: 'Nom ou numéro de chambre',
                            hintText: 'Ex. Chambre 101',
                          ),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? 'Nom de chambre obligatoire'
                              : null,
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String?>(
                          initialValue: _categoryId,
                          decoration: const InputDecoration(
                            labelText: 'Catégorie',
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('Sans catégorie'),
                            ),
                            for (final category in categories)
                              DropdownMenuItem<String?>(
                                value: category.id,
                                child: Text(category.name),
                              ),
                          ],
                          onChanged: state.isLoading
                              ? null
                              : (value) => setState(() => _categoryId = value),
                        ),
                        const SizedBox(height: 16),
                        SegmentedButton<RoomStatus>(
                          segments: [
                            for (final status in RoomStatus.values)
                              ButtonSegment(
                                value: status,
                                label: Text(status.label),
                              ),
                          ],
                          selected: {_status},
                          onSelectionChanged: state.isLoading
                              ? null
                              : (values) =>
                                    setState(() => _status = values.first),
                        ),
                        const SizedBox(height: 24),
                        FilledButton.icon(
                          key: const Key('room_submit_button'),
                          onPressed: state.isLoading ? null : _submit,
                          icon: state.isLoading
                              ? const SizedBox(
                                  height: 18,
                                  width: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.check_rounded),
                          label: Text(_isEditing ? 'Enregistrer' : 'Ajouter'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
