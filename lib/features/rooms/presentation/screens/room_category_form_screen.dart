import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/auth/auth_error_mapper.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../domain/entities/room_category_entity.dart';
import '../providers/room_providers.dart';

class RoomCategoryFormScreen extends ConsumerStatefulWidget {
  const RoomCategoryFormScreen({super.key, this.categoryId});

  final String? categoryId;

  @override
  ConsumerState<RoomCategoryFormScreen> createState() =>
      _RoomCategoryFormScreenState();
}

class _RoomCategoryFormScreenState
    extends ConsumerState<RoomCategoryFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  bool _initialized = false;

  bool get _isEditing => widget.categoryId != null;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _initialize(RoomCategoryEntity? category) {
    if (_initialized || category == null) return;
    _initialized = true;
    _nameController.text = category.name;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final controller = ref.read(roomControllerProvider.notifier);
    if (_isEditing) {
      await controller.updateCategory(
        id: widget.categoryId!,
        name: _nameController.text,
      );
    } else {
      await controller.createCategory(name: _nameController.text);
    }
    if (!mounted) return;
    final state = ref.read(roomControllerProvider);
    if (!state.hasError) context.pop();
  }

  Future<void> _delete() async {
    final id = widget.categoryId;
    if (id == null) return;
    await ref.read(roomControllerProvider.notifier).deleteCategory(id: id);
    if (!mounted) return;
    final state = ref.read(roomControllerProvider);
    if (!state.hasError) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(roomControllerProvider);
    final categoryAsync = _isEditing
        ? ref.watch(roomCategoryByIdProvider(widget.categoryId!))
        : const AsyncValue<RoomCategoryEntity?>.data(null);

    ref.listen(roomControllerProvider, (_, next) {
      if (next.hasError && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AuthErrorMapper.message(next.error!))),
        );
      }
    });

    return categoryAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (error, _) => Scaffold(body: Center(child: Text('$error'))),
      data: (category) {
        _initialize(category);
        return Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            title: Text(
              _isEditing ? 'Modifier la catégorie' : 'Ajouter une catégorie',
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
                          Icons.sell_outlined,
                          size: 62,
                          color: AppColors.zuriRed,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          key: const Key('room_category_name_field'),
                          controller: _nameController,
                          enabled: !state.isLoading,
                          decoration: const InputDecoration(
                            labelText: 'Nom de la catégorie',
                          ),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? 'Nom de catégorie obligatoire'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final suggestion in const [
                              'Catégorie A',
                              'Catégorie B',
                            ])
                              ActionChip(
                                label: Text(suggestion),
                                onPressed: state.isLoading
                                    ? null
                                    : () => setState(
                                        () => _nameController.text = suggestion,
                                      ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        FilledButton.icon(
                          key: const Key('room_category_submit_button'),
                          onPressed: state.isLoading ? null : _submit,
                          icon: const Icon(Icons.check_rounded),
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
