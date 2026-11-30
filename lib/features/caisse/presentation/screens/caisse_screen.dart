import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/auth/auth_error_mapper.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../establishment/presentation/providers/establishment_providers.dart';
import '../../../restaurant/domain/entities/commande_entity.dart';
import '../../domain/entities/caisse_session_entity.dart';
import '../providers/caisse_providers.dart';

final _amountFormat = NumberFormat('#,##0', 'fr');
final _dateTimeFormat = DateFormat('dd/MM/yyyy HH:mm', 'fr');

String _money(num value) => '${_amountFormat.format(value)} FC';

String _paymentLabel(String key) => CommandePaymentMethod.fromValue(key).label;

const _positive = Color(0xFF16A34A);
const _muted = Color(0xFF8A90A5);

Color _differenceColor(double difference) {
  if (difference.abs() < 0.5) return _positive;
  return difference < 0 ? AppColors.zuriRed : const Color(0xFFFF8A00);
}

String _differenceLabel(double difference) {
  if (difference.abs() < 0.5) return 'Caisse juste';
  final sign = difference > 0 ? '+' : '−';
  return '$sign${_money(difference.abs())}';
}

/// Page « Caisse » : activité en cours + clôture + historique des clôtures.
class CaisseScreen extends ConsumerWidget {
  const CaisseScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canManage = ref.watch(canManageCaisseProvider);
    final current = ref.watch(currentCaisseSessionProvider).valueOrNull;
    final summary =
        ref.watch(currentCaisseSummaryProvider).valueOrNull ??
        CaisseSessionSummary.empty;
    final sessions = ref.watch(caisseSessionsProvider);
    final members = ref.watch(establishmentMembersProvider).valueOrNull ?? [];
    final names = {for (final m in members) m.uid: m.fullName};

    ref.listen(caisseControllerProvider, (_, next) {
      if (next.hasError) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AuthErrorMapper.message(next.error!))),
        );
      }
    });

    if (!canManage) {
      return Scaffold(
        appBar: AppBar(title: const Text('Caisse')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'La caisse est réservée au gérant et au propriétaire.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Caisse')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 120),
        children: [
          _CurrentSessionCard(
            session: current,
            summary: summary,
            onClose: () => _closeCaisse(context, ref, summary),
          ),
          const SizedBox(height: 26),
          Text(
            'Historique des clôtures',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: AppColors.zuriNavy,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 12),
          ...sessions.when(
            loading: () => const [Center(child: CircularProgressIndicator())],
            error: (error, _) => [Text(error.toString())],
            data: (items) {
              final closed = items.where((s) => s.isClosed).toList();
              if (closed.isEmpty) {
                return const [
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'Aucune caisse clôturée pour le moment.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _muted),
                    ),
                  ),
                ];
              }
              return [
                for (final session in closed) ...[
                  _ClosedSessionTile(
                    session: session,
                    closedByName: names[session.closedByMemberId],
                  ),
                  const SizedBox(height: 10),
                ],
              ];
            },
          ),
        ],
      ),
    );
  }

  Future<void> _closeCaisse(
    BuildContext context,
    WidgetRef ref,
    CaisseSessionSummary summary,
  ) async {
    final result = await showDialog<_ClosureInput>(
      context: context,
      builder: (_) => _CloseCaisseDialog(summary: summary),
    );
    if (result == null || !context.mounted) return;

    final closed = await ref
        .read(caisseControllerProvider.notifier)
        .closeCurrentSession(
          declaredAmount: result.declaredAmount,
          note: result.note,
        );
    if (closed == null || !context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Caisse n°${closed.number} clôturée '
          '(${_differenceLabel(closed.difference ?? 0)}). '
          'Le propriétaire est notifié.',
        ),
      ),
    );
  }
}

class _CurrentSessionCard extends StatelessWidget {
  const _CurrentSessionCard({
    required this.session,
    required this.summary,
    required this.onClose,
  });

  final CaisseSessionEntity? session;
  final CaisseSessionSummary summary;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final openedLabel = session == null
        ? 'Aucun encaissement depuis la dernière clôture'
        : 'Ouverte le ${_dateTimeFormat.format(session!.openedAt)}';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.borderSubtle),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.point_of_sale_rounded, color: _positive),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  session == null
                      ? 'Activité en cours'
                      : 'Activité en cours · n°${session!.number}',
                  style: const TextStyle(
                    color: AppColors.zuriNavy,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(openedLabel, style: const TextStyle(color: _muted)),
          const SizedBox(height: 16),
          const Text('Total encaissé', style: TextStyle(color: _muted)),
          Text(
            _money(summary.totalAmount),
            style: const TextStyle(
              color: AppColors.zuriNavy,
              fontSize: 28,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            '${summary.ordersCount} commande(s) encaissée(s)',
            style: const TextStyle(color: _muted),
          ),
          if (summary.amountByPaymentMethod.isNotEmpty) ...[
            const SizedBox(height: 10),
            _PaymentBreakdown(breakdown: summary.amountByPaymentMethod),
          ],
          if (summary.unsettledOrdersCount > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFF8A00).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${summary.unsettledOrdersCount} commande(s) non soldée(s) : '
                'si vous clôturez maintenant, elles compteront pour '
                'l’activité suivante.',
                style: const TextStyle(color: Color(0xFF9A5200)),
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: onClose,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.zuriRed,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.lock_clock_outlined),
              label: const Text('Clôturer la caisse'),
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentBreakdown extends StatelessWidget {
  const _PaymentBreakdown({required this.breakdown});

  final Map<String, double> breakdown;

  @override
  Widget build(BuildContext context) {
    final entries = breakdown.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Column(
      children: [
        for (final entry in entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(child: Text(_paymentLabel(entry.key))),
                Text(
                  _money(entry.value),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ClosedSessionTile extends StatelessWidget {
  const _ClosedSessionTile({required this.session, this.closedByName});

  final CaisseSessionEntity session;
  final String? closedByName;

  @override
  Widget build(BuildContext context) {
    final difference = session.difference ?? 0;
    final color = _differenceColor(difference);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.borderSubtle),
        borderRadius: BorderRadius.circular(14),
      ),
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(
          'Caisse n°${session.number}',
          style: const TextStyle(
            color: AppColors.zuriNavy,
            fontWeight: FontWeight.w900,
          ),
        ),
        subtitle: Text(
          '${_dateTimeFormat.format(session.openedAt)} → '
          '${session.closedAt == null ? '—' : _dateTimeFormat.format(session.closedAt!)}',
          style: const TextStyle(color: _muted, fontSize: 12),
        ),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            _differenceLabel(difference),
            style: TextStyle(color: color, fontWeight: FontWeight.w800),
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        children: [
          _row('Montant application', _money(session.theoreticalAmount ?? 0)),
          _row('Montant réel déclaré', _money(session.declaredAmount ?? 0)),
          _row('Écart', _differenceLabel(difference), valueColor: color),
          _row('Commandes encaissées', '${session.ordersCount ?? 0}'),
          if (closedByName != null) _row('Clôturée par', closedByName!),
          if (session.amountByPaymentMethod.isNotEmpty) ...[
            const Divider(),
            _PaymentBreakdown(breakdown: session.amountByPaymentMethod),
          ],
          if (session.note != null) ...[
            const Divider(),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                session.note!,
                style: const TextStyle(fontStyle: FontStyle.italic),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static Widget _row(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(color: _muted)),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: valueColor ?? AppColors.zuriNavy,
            ),
          ),
        ],
      ),
    );
  }
}

class _ClosureInput {
  const _ClosureInput({required this.declaredAmount, this.note});

  final double declaredAmount;
  final String? note;
}

class _CloseCaisseDialog extends StatefulWidget {
  const _CloseCaisseDialog({required this.summary});

  final CaisseSessionSummary summary;

  @override
  State<_CloseCaisseDialog> createState() => _CloseCaisseDialogState();
}

class _CloseCaisseDialogState extends State<_CloseCaisseDialog> {
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  double? get _declared {
    final raw = _amountController.text.replaceAll(RegExp(r'[\s ]'), '');
    if (raw.isEmpty) return null;
    return double.tryParse(raw.replaceAll(',', '.'));
  }

  @override
  Widget build(BuildContext context) {
    final expected = widget.summary.totalAmount;
    final declared = _declared;
    final difference = declared == null ? null : declared - expected;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('Clôturer la caisse'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Total de l’activité (application)',
              style: TextStyle(color: _muted),
            ),
            Text(
              _money(expected),
              style: const TextStyle(
                color: AppColors.zuriNavy,
                fontSize: 24,
                fontWeight: FontWeight.w900,
              ),
            ),
            if (widget.summary.amountByPaymentMethod.isNotEmpty) ...[
              const SizedBox(height: 8),
              _PaymentBreakdown(
                breakdown: widget.summary.amountByPaymentMethod,
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _amountController,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Montant réel encaissé',
                suffixText: 'FC',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (difference != null) ...[
              const SizedBox(height: 8),
              Text(
                'Écart : ${_differenceLabel(difference)}',
                style: TextStyle(
                  color: _differenceColor(difference),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _noteController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Note (facultatif)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: declared == null || declared < 0
              ? null
              : () => Navigator.of(context).pop(
                  _ClosureInput(
                    declaredAmount: declared,
                    note: _noteController.text,
                  ),
                ),
          child: const Text('Clôturer'),
        ),
      ],
    );
  }
}
