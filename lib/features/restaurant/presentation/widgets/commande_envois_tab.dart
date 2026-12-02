import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../establishment/presentation/providers/establishment_providers.dart';
import '../../domain/entities/commande_entity.dart';
import '../../domain/entities/commande_envoi_entity.dart';
import '../providers/commande_providers.dart';
import 'pending_envoi_alert_banner.dart';

/// Onglet « Commandes » du détail : historique des envois (lignes commande)
/// avec leur statut. Le gérant y valide, rejette ou réimprime les bons.
class CommandeEnvoisTab extends ConsumerWidget {
  const CommandeEnvoisTab({
    super.key,
    required this.commande,
    required this.isLoading,
    required this.onValidate,
    required this.onReject,
    required this.onReprint,
  });

  final CommandeEntity commande;
  final bool isLoading;
  final ValueChanged<CommandeEnvoiEntity> onValidate;
  final ValueChanged<CommandeEnvoiEntity> onReject;
  final ValueChanged<CommandeEnvoiEntity> onReprint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final envois =
        ref.watch(commandeEnvoisProvider(commande.id)).valueOrNull ??
        const <CommandeEnvoiEntity>[];
    final canValidate = ref.watch(canValidateOrderLinesProvider);
    final members = ref.watch(establishmentMembersProvider).valueOrNull ?? [];
    final names = {for (final m in members) m.uid: m.fullName};
    final pendingCount = envois.where((e) => e.isPending).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 30, 18, 230),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Lignes commande',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: AppColors.zuriNavy,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            if (pendingCount > 0)
              _StatusPill(
                label: '$pendingCount en attente',
                color: const Color(0xFFFF8A00),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          canValidate
              ? 'Validez les envois des serveurs : chaque validation imprime un bon.'
              : 'Vos envois sont transmis au gérant pour validation.',
          style: const TextStyle(color: Color(0xFF8A90A5), fontSize: 13),
        ),
        const SizedBox(height: 18),
        if (envois.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 60),
            child: Center(
              child: Text(
                'Aucune ligne commande pour le moment.',
                style: TextStyle(color: Color(0xFF8A90A5)),
              ),
            ),
          ),
        for (final envoi in envois) ...[
          _EnvoiCard(
            envoi: envoi,
            authorName: names[envoi.createdByMemberId],
            validatorName: names[envoi.validatedByMemberId],
            canValidate: canValidate && commande.isEditable,
            canReprint: canValidate,
            isLoading: isLoading,
            onValidate: () => onValidate(envoi),
            onReject: () => onReject(envoi),
            onReprint: () => onReprint(envoi),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _EnvoiCard extends StatelessWidget {
  const _EnvoiCard({
    required this.envoi,
    required this.authorName,
    required this.validatorName,
    required this.canValidate,
    required this.canReprint,
    required this.isLoading,
    required this.onValidate,
    required this.onReject,
    required this.onReprint,
  });

  final CommandeEnvoiEntity envoi;
  final String? authorName;
  final String? validatorName;
  final bool canValidate;
  final bool canReprint;
  final bool isLoading;
  final VoidCallback onValidate;
  final VoidCallback onReject;
  final VoidCallback onReprint;

  static final _timeFormat = DateFormat('HH:mm');

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (envoi.status) {
      CommandeEnvoiStatus.enAttente => const Color(0xFFFF8A00),
      CommandeEnvoiStatus.validee => const Color(0xFF16A34A),
      _ => Colors.grey.shade500,
    };
    final typeColor = switch (envoi.type) {
      CommandeEnvoiType.annulation => AppColors.zuriRed,
      CommandeEnvoiType.modification => AppColors.zuriMagenta,
      _ => AppColors.zuriNavy,
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          color: envoi.isPending
              ? statusColor.withValues(alpha: 0.5)
              : AppColors.borderSubtle,
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Envoi n°${envoi.number}',
                style: const TextStyle(
                  color: AppColors.zuriNavy,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                commandeEnvoiTypeLabel(envoi.type),
                style: TextStyle(
                  color: typeColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (envoi.isPending)
                EnvoiWaitingChip(since: envoi.createdAt)
              else
                _StatusPill(
                  label: commandeEnvoiStatusLabel(envoi.status),
                  color: statusColor,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              _timeFormat.format(envoi.createdAt),
              if (authorName != null) 'par $authorName',
              if (envoi.isValidated &&
                  validatorName != null &&
                  envoi.validatedByMemberId != envoi.createdByMemberId)
                'validé par $validatorName',
            ].join(' · '),
            style: const TextStyle(color: Color(0xFF8A90A5), fontSize: 12),
          ),
          const Divider(height: 20),
          for (final item in envoi.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Text(
                      item.quantity > 0
                          ? '×${item.quantity}'
                          : '−${item.quantity.abs()}',
                      style: TextStyle(
                        color: item.quantity > 0
                            ? AppColors.zuriNavy
                            : AppColors.zuriRed,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      item.label,
                      style: const TextStyle(
                        color: AppColors.zuriNavy,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (envoi.isPending && canValidate) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: isLoading ? null : onReject,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.zuriRed,
                      side: const BorderSide(color: AppColors.zuriRed),
                    ),
                    child: const Text('Rejeter'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: isLoading ? null : onValidate,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.vertPrincipal,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.check_rounded, size: 20),
                    label: const Text('Valider'),
                  ),
                ),
              ],
            ),
          ],
          if (envoi.isValidated && canReprint) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: isLoading ? null : onReprint,
                icon: Icon(
                  envoi.needsPrint
                      ? Icons.print_disabled_outlined
                      : Icons.print_outlined,
                  size: 18,
                ),
                label: Text(
                  envoi.needsPrint
                      ? 'Bon non imprimé — Imprimer'
                      : 'Réimprimer',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
