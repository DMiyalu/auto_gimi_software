import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/auth/auth_error_mapper.dart';
import '../../../../core/auth/phone_auth_mapper.dart';
import '../../../../core/domain/app_currency.dart';
import '../../../../core/domain/business_category.dart';
import '../../../../core/domain/country_dial_code.dart';
import '../../../../core/routing/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../billing/presentation/providers/billing_providers.dart';
import '../../../clients/domain/entities/client_entity.dart';
import '../../../clients/presentation/providers/client_providers.dart';
import '../../../clients/presentation/widgets/client_avatar.dart';
import '../../../establishment/domain/models/establishment_member.dart';
import '../../../establishment/presentation/providers/establishment_providers.dart';
import '../../../billing/domain/entities/facture_entity.dart';
import '../../../printing/domain/entities/invoice_ticket_data.dart';
import '../../../printing/presentation/providers/printer_providers.dart';
import '../../../printing/presentation/utils/invoice_print_flow.dart';
import '../../../produits/domain/entities/produit_entity.dart';
import '../../../produits/presentation/providers/produit_providers.dart';
import '../../../shell/presentation/widgets/primary_bottom_navigation.dart';
import '../../domain/entities/commande_entity.dart';
import '../../domain/entities/commande_envoi_entity.dart';
import '../../domain/entities/ligne_commande_entity.dart';
import '../providers/commande_providers.dart';
import '../utils/envoi_slip_print_flow.dart';
import '../widgets/commande_envois_tab.dart';

class CommandeDetailScreen extends ConsumerStatefulWidget {
  const CommandeDetailScreen({
    super.key,
    required this.commandeId,
    this.initialTab = 1,
  });

  final String commandeId;

  /// Onglet ouvert à l'arrivée : 0 = Commandes (envois), 1 = Produits,
  /// 2 = Détails.
  final int initialTab;

  @override
  ConsumerState<CommandeDetailScreen> createState() =>
      _CommandeDetailScreenState();
}

class _CommandeDetailScreenState extends ConsumerState<CommandeDetailScreen> {
  /// 0 = Commandes (envois), 1 = Produits, 2 = Détails.
  late int _tabIndex = widget.initialTab;
  late final ConfettiController _confettiController;
  late final AudioPlayer _paymentSoundPlayer;

  @override
  void initState() {
    super.initState();
    _confettiController = ConfettiController(
      duration: const Duration(milliseconds: 2200),
    );
    // Les assets sont déclarés sous `public/` (et non `assets/`, préfixe
    // par défaut d'audioplayers).
    _paymentSoundPlayer = AudioPlayer()
      ..audioCache = AudioCache(prefix: 'public/');
  }

  @override
  void dispose() {
    _confettiController.dispose();
    _paymentSoundPlayer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final commande = ref.watch(commandeProvider(widget.commandeId));
    final lines =
        ref.watch(commandeLinesProvider(widget.commandeId)).valueOrNull ??
        const <LigneCommandeEntity>[];
    final state = ref.watch(commandeControllerProvider);
    final category = ref
        .watch(currentEstablishmentProvider)
        .valueOrNull
        ?.category;
    final canReduce = ref.watch(canReduceOrCancelOrderProvider);
    final canCollect = ref.watch(canCollectPaymentProvider);
    final envois =
        ref.watch(commandeEnvoisProvider(widget.commandeId)).valueOrNull ??
        const <CommandeEnvoiEntity>[];
    final pendingCount = envois.where((e) => e.isPending).length;

    ref.listen(commandeControllerProvider, (_, next) {
      if (next.hasError && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AuthErrorMapper.message(next.error!))),
        );
      }
    });

    return commande.when(
      data: (item) {
        if (item == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Commande')),
            body: const Center(child: Text('Commande introuvable')),
          );
        }

        final isCanceled = item.isCanceled;
        final printerCanPrint =
            ref.watch(currentPrinterStatusProvider).valueOrNull?.canPrint ??
            false;
        return Stack(
          alignment: Alignment.topCenter,
          children: [
            Scaffold(
              extendBody: true,
              backgroundColor: Colors.white,
              bottomNavigationBar: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!isCanceled)
                    _ActionsBar(
                      commande: item,
                      canPrint: printerCanPrint,
                      canCollectPayment: canCollect,
                      onPrint: () => _printInvoice(item),
                      onConfigurePrinter: () =>
                          context.push(Routes.printerSettings),
                      onCollectPayment: () => _collectPayment(item),
                    ),
                  const PrimaryBottomNavigation(location: Routes.dashboard),
                ],
              ),
              body: SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    _DetailHeader(
                      commande: item,
                      category: category,
                      onBack: () => context.canPop()
                          ? context.pop()
                          : context.go(Routes.dashboard),
                      onMore: () => _showActionsSheet(context, item),
                      onPrint: () => _printInvoice(item),
                      onCollectPayment: canCollect
                          ? () => _collectPayment(item)
                          : null,
                    ),
                    _SegmentedTabs(
                      selectedIndex: _tabIndex,
                      pendingCount: pendingCount,
                      onChanged: (index) => setState(() => _tabIndex = index),
                    ),
                    Expanded(
                      child: IndexedStack(
                        index: _tabIndex,
                        children: [
                          CommandeEnvoisTab(
                            commande: item,
                            isLoading: state.isLoading,
                            onValidate: (envoi) => _validateEnvoi(envoi, item),
                            onReject: _rejectEnvoi,
                            onReprint: (envoi) => printEnvoiSlip(
                              context,
                              ref,
                              envoi: envoi,
                              commande: item,
                            ),
                          ),
                          _ProductsTab(
                            lines: lines,
                            totalLineCount: lines.length,
                            pendingCount: pendingCount,
                            onViewPending: () => setState(() => _tabIndex = 0),
                            isCanceled: isCanceled,
                            isLoading: state.isLoading,
                            onAddProduct: () =>
                                _onAddProductPressed(context, item),
                            onIncrement: (line) async {
                              final envoi = await ref
                                  .read(commandeControllerProvider.notifier)
                                  .addProduitLine(
                                    commandeId: widget.commandeId,
                                    produitId: line.produitId,
                                  );
                              await _afterEnvoi(envoi, item);
                            },
                            onDecrement: canReduce
                                ? (line) async {
                                    final envoi = await ref
                                        .read(
                                          commandeControllerProvider.notifier,
                                        )
                                        .decrementLine(lineId: line.id);
                                    await _afterEnvoi(envoi, item);
                                  }
                                : null,
                            onRemove: canReduce
                                ? (line) async {
                                    final envoi = await ref
                                        .read(
                                          commandeControllerProvider.notifier,
                                        )
                                        .removeLine(lineId: line.id);
                                    await _afterEnvoi(envoi, item);
                                  }
                                : null,
                          ),
                          _DetailsTab(
                            commande: item,
                            lines: lines,
                            isCanceled: isCanceled,
                            onViewProducts: () => setState(() => _tabIndex = 1),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            IgnorePointer(
              child: ConfettiWidget(
                confettiController: _confettiController,
                blastDirectionality: BlastDirectionality.explosive,
                shouldLoop: false,
                numberOfParticles: 24,
                maxBlastForce: 22,
                minBlastForce: 8,
                gravity: 0.4,
                colors: const [
                  AppColors.zuriRed,
                  AppColors.zuriPink,
                  AppColors.zuriMagenta,
                  AppColors.zuriNavy,
                ],
              ),
            ),
          ],
        );
      },
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('Commande')),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: const Text('Commande')),
        body: Center(child: Text(error.toString())),
      ),
    );
  }

  void _onAddProductPressed(BuildContext context, CommandeEntity commande) {
    if (commande.isEditable) {
      _showAddProductSheet(context);
      return;
    }

    final message = switch (commande.statusKey) {
      CommandeStatus.cloturee => 'Cette commande est déjà clôturée et payée.',
      CommandeStatus.annulees => 'Cette commande est déjà annulée.',
      CommandeStatus.aPayer =>
        'Cette commande est à payer et ne peut plus être modifiée.',
      _ => 'Cette commande ne peut plus être modifiée.',
    };

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _showAddProductSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetRadius),
      builder: (_) => _AddProductSheet(
        commandeId: widget.commandeId,
        onEnvoiCreated: (envoi) async {
          final commande = ref
              .read(commandeProvider(widget.commandeId))
              .valueOrNull;
          if (commande != null) await _afterEnvoi(envoi, commande);
        },
      ),
    );
  }

  /// Après un envoi : imprime le bon s'il est validé (gérant), sinon informe
  /// l'agent que sa demande attend la validation du gérant.
  Future<void> _afterEnvoi(
    CommandeEnvoiEntity? envoi,
    CommandeEntity commande,
  ) async {
    if (envoi == null || !mounted) return;
    if (envoi.isPending) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Envoi n°${envoi.number} transmis au gérant pour validation.',
            ),
          ),
        );
      return;
    }
    await printEnvoiSlip(context, ref, envoi: envoi, commande: commande);
  }

  Future<void> _validateEnvoi(
    CommandeEnvoiEntity envoi,
    CommandeEntity commande,
  ) async {
    final validated = await ref
        .read(commandeControllerProvider.notifier)
        .validateEnvoi(envoiId: envoi.id);
    if (validated == null || !mounted) return;
    await printEnvoiSlip(context, ref, envoi: validated, commande: commande);
  }

  Future<void> _rejectEnvoi(CommandeEnvoiEntity envoi) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Rejeter l’envoi n°${envoi.number} ?'),
        content: const Text(
          'Les produits de cet envoi ne seront pas ajoutés à la commande.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Retour'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.zuriRed),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Rejeter'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref
        .read(commandeControllerProvider.notifier)
        .rejectEnvoi(envoiId: envoi.id);
  }

  Future<void> _cancelCommande(CommandeEntity commande) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Annuler la commande ?'),
        content: const Text(
          'Les produits seront remis en stock et un bon d’annulation sera '
          'imprimé.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Retour'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.zuriRed),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Annuler la commande'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final envoi = await ref
        .read(commandeControllerProvider.notifier)
        .cancelCommande(commandeId: commande.id);
    if (envoi == null || !mounted) return;
    await printEnvoiSlip(context, ref, envoi: envoi, commande: commande);
  }

  Future<void> _printInvoice(CommandeEntity commande) async {
    final confirmed = await confirmPrintInvoice(context, ref);
    if (!confirmed || !mounted) return;

    final establishment = await ref.read(currentEstablishmentProvider.future);
    final lines = await ref.read(commandeLinesProvider(commande.id).future);
    final client = commande.clientId != null
        ? await ref.read(clientByIdProvider(commande.clientId!).future)
        : null;
    final facture = await ref.read(
      factureForActivityProvider(
        BillingActivityRef(type: BillingActivityType.commande, id: commande.id),
      ).future,
    );

    if (!mounted) return;

    final data = InvoiceTicketData(
      establishmentName: establishment?.name ?? 'Facture',
      establishmentPhone: establishment?.phone,
      logoBase64: establishment?.logoBase64,
      headerLines: establishment?.invoiceHeaderLines ?? const [],
      footerLines: establishment?.invoiceFooterLines ?? const [],
      reference: facture?.reference ?? commande.reference,
      date: facture?.issuedAt ?? DateTime.now(),
      clientName: client?.name,
      clientPhone: client?.displayPhone,
      lines: [
        for (final line in lines)
          InvoiceTicketLine(
            label: line.label,
            quantity: line.quantity,
            unitPrice: line.unitPrice,
            lineAmount: line.lineAmount,
          ),
      ],
      totalAmount: facture?.totalAmount ?? commande.totalAmount,
      paidAmount: facture?.paidAmount,
      balanceDue: facture?.balanceDue,
      currency: facture?.currency ?? AppCurrency.cdf,
      statusLabel: facture?.status.label ?? commande.statusLabel,
    );

    final success = await printInvoiceTicket(context, ref, data);
    if (success && commande.isEditable) {
      await ref
          .read(commandeControllerProvider.notifier)
          .markAwaitingPayment(commandeId: commande.id);
    }
  }

  Future<void> _collectPayment(CommandeEntity commande) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _PaymentConfirmationDialog(totalAmount: commande.totalAmount),
    );
    if (confirmed != true || !mounted) return;

    final paymentMethod = await showDialog<CommandePaymentMethod>(
      context: context,
      builder: (_) => const _PaymentMethodDialog(),
    );
    if (paymentMethod == null || !mounted) return;

    await ref
        .read(commandeControllerProvider.notifier)
        .registerPayment(commandeId: commande.id, paymentMethod: paymentMethod);
    if (!mounted) return;
    if (ref.read(commandeControllerProvider).hasError) return;

    await _celebratePayment();
  }

  Future<void> _celebratePayment() async {
    HapticFeedback.mediumImpact();
    _confettiController.play();
    // Best-effort : un souci de plugin audio (plateforme, permissions,
    // sortie audio indisponible) ne doit jamais faire échouer le paiement.
    unawaited(
      _paymentSoundPlayer
          .play(AssetSource('audio/cash_success.wav'))
          .catchError((_) {}),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(content: Text('Paiement encaissé — commande clôturée.')),
      );
  }

  void _showActionsSheet(BuildContext context, CommandeEntity commande) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetRadius),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.print_outlined),
                  title: const Text('Imprimer'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _printInvoice(commande);
                  },
                ),
                if (commande.canCollectPayment &&
                    ref.read(canCollectPaymentProvider))
                  ListTile(
                    leading: const Icon(Icons.payments_outlined),
                    title: const Text('Encaisser le paiement'),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _collectPayment(commande);
                    },
                  ),
                if (commande.canBeCanceled &&
                    ref.read(canReduceOrCancelOrderProvider))
                  ListTile(
                    leading: const Icon(
                      Icons.cancel_outlined,
                      color: AppColors.zuriRed,
                    ),
                    title: const Text('Annuler la commande'),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _cancelCommande(commande);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DetailHeader extends StatelessWidget {
  const _DetailHeader({
    required this.commande,
    required this.category,
    required this.onBack,
    required this.onMore,
    required this.onPrint,
    required this.onCollectPayment,
  });

  final CommandeEntity commande;
  final BusinessCategory? category;
  final VoidCallback onBack;
  final VoidCallback onMore;
  final VoidCallback onPrint;
  final VoidCallback? onCollectPayment;

  @override
  Widget build(BuildContext context) {
    final title = commande.context ?? commande.reference;
    final accent = _accentForTitle(title, category);

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 28),
      child: Row(
        children: [
          _CircleActionButton(
            icon: Icons.arrow_back_rounded,
            onTap: onBack,
            iconSize: 32,
          ),
          const SizedBox(width: 18),
          CircleAvatar(
            radius: 34,
            backgroundColor: accent.withValues(alpha: 0.12),
            child: Icon(
              _iconForTitle(title, category),
              color: accent,
              size: 36,
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: AppColors.zuriNavy,
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                    height: 1.05,
                  ),
                ),
                if (title != commande.reference) ...[
                  const SizedBox(height: 4),
                  Text(
                    commande.reference,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF8A90A5),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          _CircleActionButton(
            icon: Icons.print_outlined,
            onTap: onPrint,
            iconSize: 30,
          ),
          if (commande.canCollectPayment && onCollectPayment != null) ...[
            const SizedBox(width: 14),
            _CircleActionButton(
              icon: Icons.payments_outlined,
              onTap: onCollectPayment!,
              iconSize: 30,
            ),
          ],
          const SizedBox(width: 14),
          _CircleActionButton(
            icon: Icons.more_horiz_rounded,
            onTap: onMore,
            iconSize: 32,
          ),
        ],
      ),
    );
  }

  static IconData _iconForTitle(String title, BusinessCategory? category) {
    final lower = title.toLowerCase();
    if (lower.contains('livraison')) {
      return Icons.delivery_dining_outlined;
    }
    if (lower.contains('emporter')) return Icons.shopping_bag_outlined;
    return Icons.table_restaurant_outlined;
  }

  static Color _accentForTitle(String title, BusinessCategory? category) {
    final lower = title.toLowerCase();
    if (lower.contains('livraison')) {
      return AppColors.zuriMagenta;
    }
    if (lower.contains('emporter')) return AppColors.zuriPink;
    return AppColors.zuriRed;
  }
}

class _SegmentedTabs extends StatelessWidget {
  const _SegmentedTabs({
    required this.selectedIndex,
    required this.onChanged,
    this.pendingCount = 0,
  });

  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final int pendingCount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Container(
        height: 78,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppColors.borderSubtle),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            _TabButton(
              label: 'Commandes',
              selected: selectedIndex == 0,
              badgeCount: pendingCount,
              onTap: () => onChanged(0),
            ),
            _TabButton(
              label: 'Produits',
              selected: selectedIndex == 1,
              onTap: () => onChanged(1),
            ),
            _TabButton(
              label: 'Détails',
              selected: selectedIndex == 2,
              onTap: () => onChanged(2),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Stack(
          alignment: Alignment.bottomCenter,
          children: [
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected
                            ? AppColors.zuriRed
                            : const Color(0xFF8A90A5),
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (badgeCount > 0) ...[
                    const SizedBox(width: 6),
                    CircleAvatar(
                      radius: 10,
                      backgroundColor: const Color(0xFFFF8A00),
                      child: Text(
                        '$badgeCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 160),
              opacity: selected ? 1 : 0,
              child: Container(
                height: 3,
                width: double.infinity,
                color: AppColors.zuriRed,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProductsTab extends StatelessWidget {
  const _ProductsTab({
    required this.lines,
    required this.totalLineCount,
    this.pendingCount = 0,
    this.onViewPending,
    required this.isCanceled,
    required this.isLoading,
    required this.onAddProduct,
    required this.onIncrement,
    required this.onDecrement,
    required this.onRemove,
  });

  final List<LigneCommandeEntity> lines;
  final int totalLineCount;
  final int pendingCount;
  final VoidCallback? onViewPending;
  final bool isCanceled;
  final bool isLoading;
  final VoidCallback onAddProduct;
  final ValueChanged<LigneCommandeEntity> onIncrement;

  /// `null` : réduction réservée au gérant (agent connecté).
  final ValueChanged<LigneCommandeEntity>? onDecrement;
  final ValueChanged<LigneCommandeEntity>? onRemove;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 30, 18, 230),
      children: [
        const Text(
          'Lignes',
          style: TextStyle(fontSize: 1, color: Colors.transparent),
        ),
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      'Liste des produits',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: AppColors.zuriNavy,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.borderSubtle),
                      borderRadius: BorderRadius.circular(AppRadius.chip),
                    ),
                    child: Text(
                      '$totalLineCount',
                      style: const TextStyle(
                        color: Color(0xFF8A90A5),
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: onAddProduct,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.zuriRed,
                side: const BorderSide(color: AppColors.borderSubtle),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('Ajouter'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (pendingCount > 0) ...[
          Material(
            color: const Color(0xFFFF8A00).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
            child: ListTile(
              dense: true,
              leading: const Icon(
                Icons.hourglass_top_rounded,
                color: Color(0xFFFF8A00),
              ),
              title: Text(
                pendingCount == 1
                    ? '1 envoi en attente de validation'
                    : '$pendingCount envois en attente de validation',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: const Text(
                'Les produits apparaîtront ici une fois validés par le gérant.',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: onViewPending,
            ),
          ),
          const SizedBox(height: 18),
        ],
        if (isCanceled) ...[
          const Text(
            'Commande annulée : les produits ont été remis en stock.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 18),
        ],
        _LineListCard(
          lines: lines,
          isCanceled: isCanceled,
          isLoading: isLoading,
          onIncrement: onIncrement,
          onDecrement: onDecrement,
          onRemove: onRemove,
        ),
        const SizedBox(height: 86),
        const _EmptyProductsHint(
          title: 'Ajoutez des produits à la commande',
          subtitle: 'Les articles apparaîtront ici',
        ),
      ],
    );
  }
}

class _LineListCard extends StatelessWidget {
  const _LineListCard({
    required this.lines,
    required this.isCanceled,
    required this.isLoading,
    required this.onIncrement,
    required this.onDecrement,
    required this.onRemove,
  });

  final List<LigneCommandeEntity> lines;
  final bool isCanceled;
  final bool isLoading;
  final ValueChanged<LigneCommandeEntity> onIncrement;
  final ValueChanged<LigneCommandeEntity>? onDecrement;
  final ValueChanged<LigneCommandeEntity>? onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.borderSubtle),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          if (lines.isEmpty)
            const SizedBox(height: 164)
          else
            for (var index = 0; index < lines.length; index++) ...[
              _ProductLineTile(
                line: lines[index],
                isCanceled: isCanceled,
                isLoading: isLoading,
                onIncrement: () => onIncrement(lines[index]),
                onDecrement: onDecrement == null
                    ? null
                    : () => onDecrement!(lines[index]),
                onRemove: onRemove == null
                    ? null
                    : () => onRemove!(lines[index]),
              ),
              if (index < lines.length - 1)
                const Divider(height: 1, color: AppColors.borderSubtle),
            ],
        ],
      ),
    );
  }
}

class _ProductLineTile extends StatelessWidget {
  const _ProductLineTile({
    required this.line,
    required this.isCanceled,
    required this.isLoading,
    required this.onIncrement,
    required this.onDecrement,
    required this.onRemove,
  });

  final LigneCommandeEntity line;
  final bool isCanceled;
  final bool isLoading;
  final VoidCallback onIncrement;

  /// `null` pour un agent : seule la gestion peut réduire / retirer.
  final VoidCallback? onDecrement;
  final VoidCallback? onRemove;

  static final _amountFormat = NumberFormat('#,##0', 'fr');

  Future<void> _confirmRemove(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Retirer le produit'),
        content: Text('Supprimer « ${line.label} » de la commande ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.zuriRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed == true) onRemove?.call();
  }

  @override
  Widget build(BuildContext context) {
    final unitTotalLabel =
        '${_amountFormat.format(line.unitPrice)} FC × ${line.quantity}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ProductThumb(label: line.label),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        line.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.zuriNavy,
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          height: 1.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _QuantityStepper(
                      quantity: line.quantity,
                      disabled: isCanceled || isLoading,
                      onIncrement: onIncrement,
                      onDecrement: onDecrement,
                    ),
                    if (!isCanceled && onRemove != null)
                      IconButton(
                        tooltip: 'Retirer',
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 36,
                        ),
                        onPressed: isLoading
                            ? null
                            : () => _confirmRemove(context),
                        icon: const Icon(
                          Icons.delete_outline,
                          color: AppColors.zuriRed,
                          size: 22,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        unitTotalLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF8A90A5),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '${_amountFormat.format(line.lineAmount)} FC',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.zuriNavy,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductThumb extends StatelessWidget {
  const _ProductThumb({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final lower = label.toLowerCase();
    final isDrink = lower.contains('coca') || lower.contains('jus');
    final color = _colorFor(lower);

    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Center(
        child: isDrink
            ? Text(
                lower.contains('coca') ? 'Coca' : 'Jus',
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              )
            : Icon(Icons.restaurant_menu_rounded, color: color, size: 26),
      ),
    );
  }

  static Color _colorFor(String label) {
    if (label.contains('poulet')) return AppColors.zuriRed;
    if (label.contains('riz')) return AppColors.zuriPink;
    if (label.contains('alloco')) return AppColors.zuriMagenta;
    if (label.contains('coca')) return const Color(0xFFFF6B9D);
    return AppColors.zuriPink;
  }
}

class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper({
    required this.quantity,
    required this.disabled,
    required this.onIncrement,
    required this.onDecrement,
  });

  final int quantity;
  final bool disabled;
  final VoidCallback onIncrement;
  final VoidCallback? onDecrement;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 104,
      height: 36,
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.borderSubtle),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          _StepperButton(
            icon: Icons.remove_rounded,
            onTap: disabled ? null : onDecrement,
          ),
          Container(width: 1, color: AppColors.borderSubtle),
          Expanded(
            child: Center(
              child: Text(
                '$quantity',
                style: const TextStyle(
                  color: AppColors.zuriNavy,
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
          Container(width: 1, color: AppColors.borderSubtle),
          _StepperButton(
            icon: Icons.add_rounded,
            onTap: disabled ? null : onIncrement,
          ),
        ],
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        width: 34,
        height: double.infinity,
        child: Icon(icon, color: AppColors.zuriRed, size: 18),
      ),
    );
  }
}

class _EmptyProductsHint extends StatelessWidget {
  const _EmptyProductsHint({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(
          Icons.inventory_2_outlined,
          size: 72,
          color: AppColors.zuriRed.withValues(alpha: 0.22),
        ),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.zuriNavy,
            fontSize: 18,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFF8A90A5),
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// Barre d'actions du bas, commune aux deux onglets ("Produits" et
/// "Détails") : total de la commande, impression de la facture et
/// encaissement du paiement.
class _ActionsBar extends StatelessWidget {
  const _ActionsBar({
    required this.commande,
    required this.canPrint,
    this.canCollectPayment = true,
    required this.onPrint,
    required this.onConfigurePrinter,
    required this.onCollectPayment,
  });

  final CommandeEntity commande;
  final bool canPrint;

  /// Encaissement réservé au gérant / propriétaire.
  final bool canCollectPayment;
  final VoidCallback onPrint;
  final VoidCallback onConfigurePrinter;
  final VoidCallback onCollectPayment;

  static final _amountFormat = NumberFormat('#,##0', 'fr');

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      bottom: false,
      minimum: const EdgeInsets.fromLTRB(18, 0, 18, 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppColors.borderSubtle),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.035),
              blurRadius: 18,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'Total',
                  style: TextStyle(
                    color: Color(0xFF8A90A5),
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '${_amountFormat.format(commande.totalAmount)} FC',
                  style: const TextStyle(
                    color: AppColors.zuriNavy,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (commande.isClosed) ...[const Spacer(), const _PaidBadge()],
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: OutlinedButton.icon(
                      onPressed: canPrint ? onPrint : onConfigurePrinter,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.zuriRed,
                        side: const BorderSide(color: AppColors.zuriRed),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      icon: Icon(
                        canPrint
                            ? Icons.print_outlined
                            : Icons.settings_outlined,
                        size: 22,
                      ),
                      label: Text(
                        canPrint
                            ? 'Imprimer facture'
                            : 'Configurer une imprimante',
                      ),
                    ),
                  ),
                ),
                if (commande.canCollectPayment && canCollectPayment) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 54,
                      child: FilledButton.icon(
                        onPressed: onCollectPayment,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.vertPrincipal,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        icon: const Icon(Icons.payments_outlined, size: 22),
                        label: const Text('Encaisser paiement'),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PaidBadge extends StatelessWidget {
  const _PaidBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.vertPrincipal.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.check_circle_rounded,
            color: AppColors.vertPrincipal,
            size: 15,
          ),
          SizedBox(width: 5),
          Text(
            'Payée',
            style: TextStyle(
              color: AppColors.vertPrincipal,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentConfirmationDialog extends StatelessWidget {
  const _PaymentConfirmationDialog({required this.totalAmount});

  final double totalAmount;

  static final _amountFormat = NumberFormat('#,##0', 'fr');

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('Encaisser le paiement'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Le total à encaisser est :',
            style: TextStyle(color: Color(0xFF8A90A5), fontSize: 14),
          ),
          const SizedBox(height: 8),
          Text(
            '${_amountFormat.format(totalAmount)} FC',
            style: const TextStyle(
              color: AppColors.zuriNavy,
              fontSize: 30,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Annuler'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.vertPrincipal,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          icon: const Icon(Icons.payments_outlined),
          label: const Text('Argent encaissé'),
        ),
      ],
    );
  }
}

class _PaymentMethodDialog extends StatefulWidget {
  const _PaymentMethodDialog();

  @override
  State<_PaymentMethodDialog> createState() => _PaymentMethodDialogState();
}

class _PaymentMethodDialogState extends State<_PaymentMethodDialog> {
  CommandePaymentMethod _method = CommandePaymentMethod.cash;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('Mode de paiement'),
      content: DropdownButtonFormField<CommandePaymentMethod>(
        initialValue: _method,
        decoration: InputDecoration(
          labelText: 'Mode de paiement',
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: AppColors.borderSubtle),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: AppColors.borderSubtle),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: AppColors.zuriRed, width: 1.3),
          ),
        ),
        items: [
          for (final method in CommandePaymentMethod.values)
            DropdownMenuItem(value: method, child: Text(method.label)),
        ],
        onChanged: (value) {
          if (value != null) setState(() => _method = value);
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.vertPrincipal,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(context).pop(_method),
          icon: const Icon(Icons.check_rounded),
          label: const Text('Valider'),
        ),
      ],
    );
  }
}

class _DetailsTab extends ConsumerStatefulWidget {
  const _DetailsTab({
    required this.commande,
    required this.lines,
    required this.isCanceled,
    required this.onViewProducts,
  });

  final CommandeEntity commande;
  final List<LigneCommandeEntity> lines;
  final bool isCanceled;
  final VoidCallback onViewProducts;

  @override
  ConsumerState<_DetailsTab> createState() => _DetailsTabState();
}

class _DetailsTabState extends ConsumerState<_DetailsTab> {
  static final _defaultCountry = SupportedCountries.all.firstWhere(
    (country) => country.isoCode == 'CD',
  );

  late CountryDialCode _country = _defaultCountry;
  final _localController = TextEditingController();
  final _clientNameController = TextEditingController();
  bool _showNewClientForm = false;

  @override
  void dispose() {
    _localController.dispose();
    _clientNameController.dispose();
    super.dispose();
  }

  Future<void> _selectClient(ClientEntity client) async {
    await ref
        .read(commandeControllerProvider.notifier)
        .attachClient(commandeId: widget.commande.id, clientId: client.id);
    if (!mounted) return;
    if (!ref.read(commandeControllerProvider).hasError) {
      setState(_localController.clear);
    }
  }

  Future<void> _createAndSelectClient() async {
    final phone = _fullPhone;
    final name = _clientNameController.text.trim();
    if (!PhoneAuthMapper.isValidFullNumber(phone) || name.isEmpty) return;

    final client = await ref
        .read(clientControllerProvider.notifier)
        .createClient(name: name, whatsappPhone: phone);
    if (!mounted) return;
    if (ref.read(clientControllerProvider).hasError) return;

    await _selectClient(client);
    if (!mounted) return;
    setState(() {
      _showNewClientForm = false;
      _clientNameController.clear();
    });
  }

  String get _fullPhone => PhoneAuthMapper.combine(
    dialCode: _country.dialCode,
    localNumber: _localController.text,
  );

  void _showServedByPicker(List<EstablishmentMember> members) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.22),
      isScrollControlled: true,
      builder: (sheetContext) {
        return _TeamMemberPickerSheet(
          selectedMemberId: widget.commande.servedByMemberId,
          members: members,
          onSelected: (memberId) {
            Navigator.of(sheetContext).pop();
            ref
                .read(commandeControllerProvider.notifier)
                .assignServedByMember(
                  commandeId: widget.commande.id,
                  memberId: memberId,
                );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final clientId = widget.commande.clientId;
    final clientAsync = clientId == null
        ? null
        : ref.watch(clientByIdProvider(clientId));
    final enabled = !widget.isCanceled;
    final fullPhone = _fullPhone;
    final hasPhoneInput = PhoneAuthMapper.normalize(
      _localController.text,
    ).isNotEmpty;
    final suggestions = !hasPhoneInput
        ? const <ClientEntity>[]
        : (ref.watch(clientsProvider).valueOrNull ?? const <ClientEntity>[])
              .where((client) => client.whatsappPhone.contains(fullPhone))
              .toList();
    final members = ref.watch(establishmentMembersProvider).valueOrNull ?? [];
    final selectedMember = _findMember(
      members,
      widget.commande.servedByMemberId,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 30, 18, 230),
      children: [
        Text(
          'Client (optionnel)',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: AppColors.zuriNavy,
            fontSize: 20,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 14),
        _PhoneEntryField(
          country: _country,
          controller: _localController,
          enabled: enabled,
          onCountryChanged: (country) => setState(() => _country = country),
          onChanged: (_) => setState(() => _showNewClientForm = false),
        ),
        if (enabled && hasPhoneInput) ...[
          const SizedBox(height: 10),
          _ClientSuggestionsPanel(
            clients: suggestions,
            onSelect: _selectClient,
            showNewClientForm: _showNewClientForm,
            nameController: _clientNameController,
            canCreate: PhoneAuthMapper.isValidFullNumber(fullPhone),
            isLoading: ref.watch(clientControllerProvider).isLoading,
            onShowNewClientForm: () =>
                setState(() => _showNewClientForm = true),
            onNameChanged: (_) => setState(() {}),
            onCreateClient: _createAndSelectClient,
          ),
        ],
        if (clientAsync != null) ...[
          const SizedBox(height: 18),
          clientAsync.when(
            data: (client) => client == null
                ? const SizedBox.shrink()
                : _SelectedClientCard(
                    client: client,
                    onRemove: enabled
                        ? () => ref
                              .read(commandeControllerProvider.notifier)
                              .detachClient(widget.commande.id)
                        : null,
                  ),
            loading: () => const SizedBox.shrink(),
            error: (_, _) => const SizedBox.shrink(),
          ),
        ],
        const SizedBox(height: 24),
        Text(
          'Servi par (membre de l’équipe)',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: AppColors.zuriNavy,
            fontSize: 20,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 14),
        _TeamMemberSelectorField(
          member: selectedMember,
          enabled:
              enabled &&
              members.isNotEmpty &&
              ref.watch(activityAuthorScopeProvider) == null,
          onTap: () => _showServedByPicker(members),
        ),
        const SizedBox(height: 32),
        Row(
          children: [
            Text(
              'Résumé des articles',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: AppColors.zuriNavy,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.borderSubtle),
                borderRadius: BorderRadius.circular(AppRadius.chip),
              ),
              child: Text(
                '${widget.lines.length} articles',
                style: const TextStyle(
                  color: Color(0xFF8A90A5),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const Spacer(),
            InkWell(
              borderRadius: BorderRadius.circular(100),
              onTap: widget.onViewProducts,
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.zuriNavy,
                  size: 26,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _ArticlesSummaryCard(
          lines: widget.lines,
          totalAmount: widget.commande.totalAmount,
        ),
        if (widget.isCanceled) ...[
          const SizedBox(height: 18),
          const Text(
            'Commande annulée : les produits ont été remis en stock.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF8A90A5),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }

  EstablishmentMember? _findMember(
    List<EstablishmentMember> members,
    String? memberId,
  ) {
    if (memberId == null || memberId.isEmpty) return null;
    for (final member in members) {
      if (member.uid == memberId) return member;
    }
    return null;
  }
}

class _PhoneEntryField extends StatelessWidget {
  const _PhoneEntryField({
    required this.country,
    required this.controller,
    required this.enabled,
    required this.onCountryChanged,
    required this.onChanged,
  });

  final CountryDialCode country;
  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<CountryDialCode> onCountryChanged;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.borderSubtle),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          DropdownButtonHideUnderline(
            child: DropdownButton<CountryDialCode>(
              value: country,
              isDense: true,
              onChanged: enabled
                  ? (value) {
                      if (value != null) onCountryChanged(value);
                    }
                  : null,
              selectedItemBuilder: (_) {
                return SupportedCountries.all
                    .map(
                      (c) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            c.flagEmoji,
                            style: const TextStyle(fontSize: 18),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            c.displayCode,
                            style: const TextStyle(
                              color: AppColors.zuriNavy,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    )
                    .toList();
              },
              items: SupportedCountries.all
                  .map(
                    (c) => DropdownMenuItem(
                      value: c,
                      child: Text(
                        '${c.flagEmoji} ${c.displayCode} ${c.name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(width: 12),
          Container(width: 1, height: 28, color: AppColors.borderSubtle),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: controller,
              enabled: enabled,
              keyboardType: TextInputType.phone,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: onChanged,
              decoration: const InputDecoration(
                border: InputBorder.none,
                isDense: true,
                hintText: '81 234 5678',
                hintStyle: TextStyle(
                  color: Color(0xFF9AA0B7),
                  fontSize: 17,
                  fontWeight: FontWeight.w500,
                ),
              ),
              style: const TextStyle(
                color: AppColors.zuriNavy,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Résultats affichés en direct sous le champ téléphone, au fil de la
/// saisie — même traitement visuel que `_TablePickerSheet` (carte
/// arrondie, fond gris clair) pour une expérience cohérente entre la
/// sélection de table et celle du client.
class _ClientSuggestionsPanel extends StatelessWidget {
  const _ClientSuggestionsPanel({
    required this.clients,
    required this.onSelect,
    required this.showNewClientForm,
    required this.nameController,
    required this.canCreate,
    required this.isLoading,
    required this.onShowNewClientForm,
    required this.onNameChanged,
    required this.onCreateClient,
  });

  final List<ClientEntity> clients;
  final ValueChanged<ClientEntity> onSelect;
  final bool showNewClientForm;
  final TextEditingController nameController;
  final bool canCreate;
  final bool isLoading;
  final VoidCallback onShowNewClientForm;
  final ValueChanged<String> onNameChanged;
  final VoidCallback onCreateClient;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxHeight: 260),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F9FC),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: clients.isEmpty
          ? _NewClientPrompt(
              showForm: showNewClientForm,
              nameController: nameController,
              canCreate: canCreate,
              isLoading: isLoading,
              onShowForm: onShowNewClientForm,
              onNameChanged: onNameChanged,
              onCreate: onCreateClient,
            )
          : ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: ListView.separated(
                padding: const EdgeInsets.all(8),
                shrinkWrap: true,
                physics: const BouncingScrollPhysics(),
                itemCount: clients.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (context, index) {
                  final client = clients[index];
                  return _ClientSuggestionTile(
                    client: client,
                    index: index,
                    onTap: () => onSelect(client),
                  );
                },
              ),
            ),
    );
  }
}

class _NewClientPrompt extends StatelessWidget {
  const _NewClientPrompt({
    required this.showForm,
    required this.nameController,
    required this.canCreate,
    required this.isLoading,
    required this.onShowForm,
    required this.onNameChanged,
    required this.onCreate,
  });

  final bool showForm;
  final TextEditingController nameController;
  final bool canCreate;
  final bool isLoading;
  final VoidCallback onShowForm;
  final ValueChanged<String> onNameChanged;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final canSubmit =
        canCreate && nameController.text.trim().isNotEmpty && !isLoading;

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Text(
              'Aucun client trouvé avec ce numéro.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFF8A90A5),
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: showForm ? null : onShowForm,
            icon: const Icon(Icons.person_add_alt_1_outlined),
            label: const Text('Enregistrer comme nouveau client'),
          ),
          if (showForm) ...[
            const SizedBox(height: 8),
            TextField(
              controller: nameController,
              enabled: !isLoading,
              textInputAction: TextInputAction.done,
              onChanged: onNameChanged,
              onSubmitted: (_) {
                if (canSubmit) onCreate();
              },
              decoration: InputDecoration(
                labelText: 'Nom complet',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: AppColors.borderSubtle),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: AppColors.borderSubtle),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(
                    color: AppColors.zuriRed,
                    width: 1.3,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: canSubmit ? onCreate : null,
              icon: isLoading
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check_rounded),
              label: const Text('Créer le client'),
            ),
          ],
        ],
      ),
    );
  }
}

class _ClientSuggestionTile extends StatelessWidget {
  const _ClientSuggestionTile({
    required this.client,
    required this.index,
    required this.onTap,
  });

  final ClientEntity client;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 160 + (index.clamp(0, 5) * 30)),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 8),
            child: child,
          ),
        );
      },
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: SizedBox(
            height: 58,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  ClientAvatar(client: client),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          client.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.zuriNavy,
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          client.displayPhone,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF8A90A5),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.zuriRed,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectedClientCard extends StatelessWidget {
  const _SelectedClientCard({required this.client, required this.onRemove});

  final ClientEntity client;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.borderSubtle),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(
              color: Color(0xFFEDEEF3),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.person_outline_rounded,
              color: AppColors.zuriNavy,
              size: 28,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  client.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.zuriNavy,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  client.displayPhone,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF8A90A5),
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (onRemove != null)
            IconButton(
              tooltip: 'Retirer le client',
              onPressed: onRemove,
              icon: const Icon(
                Icons.close_rounded,
                color: Color(0xFF8A90A5),
                size: 24,
              ),
            ),
        ],
      ),
    );
  }
}

class _TeamMemberSelectorField extends StatelessWidget {
  const _TeamMemberSelectorField({
    required this.member,
    required this.enabled,
    required this.onTap,
  });

  final EstablishmentMember? member;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = member == null
        ? 'Aucun membre sélectionné'
        : _memberName(member!);
    final subtitle = member == null
        ? 'Sélectionner la personne qui a reçu la commande'
        : '${member!.role.label}${member!.phoneVerified ? '' : ' • Invitation en attente'}';

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: enabled ? 1 : 0.55,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: enabled ? onTap : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AppColors.borderSubtle),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.zuriRed.withValues(alpha: 0.10),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.badge_outlined,
                    color: AppColors.zuriRed,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.zuriNavy,
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF8A90A5),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: AppColors.zuriNavy,
                  size: 28,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TeamMemberPickerSheet extends StatelessWidget {
  const _TeamMemberPickerSheet({
    required this.selectedMemberId,
    required this.members,
    required this.onSelected,
  });

  final String? selectedMemberId;
  final List<EstablishmentMember> members;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final options = <EstablishmentMember?>[null, ...members];

    return SafeArea(
      top: false,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        builder: (context, value, child) {
          return Opacity(
            opacity: value,
            child: Transform.translate(
              offset: Offset(0, (1 - value) * 22),
              child: child,
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(28),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 30,
                  offset: const Offset(0, 18),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE6E8EF),
                      borderRadius: BorderRadius.circular(100),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: AppColors.violetPrincipal.withValues(
                            alpha: 0.10,
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.badge_outlined,
                          color: AppColors.violetPrincipal,
                        ),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Servi par',
                              style: TextStyle(
                                color: Color(0xFF101529),
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Associez cette commande à un membre.',
                              style: TextStyle(
                                color: Color(0xFF707792),
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 320),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8F9FC),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: ListView.separated(
                        padding: const EdgeInsets.all(8),
                        shrinkWrap: true,
                        physics: const BouncingScrollPhysics(),
                        itemCount: options.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final member = options[index];
                          final selected = member == null
                              ? selectedMemberId == null
                              : member.uid == selectedMemberId;
                          return _TeamMemberOptionTile(
                            member: member,
                            selected: selected,
                            index: index,
                            onTap: () => onSelected(member?.uid),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TeamMemberOptionTile extends StatelessWidget {
  const _TeamMemberOptionTile({
    required this.member,
    required this.selected,
    required this.index,
    required this.onTap,
  });

  final EstablishmentMember? member;
  final bool selected;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = member == null ? 'Aucun membre' : _memberName(member!);
    final subtitle = member == null
        ? 'Ne pas associer cette commande'
        : '${member!.role.label}${member!.phoneVerified ? '' : ' • Invitation en attente'}';

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 180 + (index.clamp(0, 5) * 34)),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 10),
            child: child,
          ),
        );
      },
      child: Material(
        color: selected ? AppColors.violetPrincipal : Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: SizedBox(
            height: 58,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Icon(
                    member == null
                        ? Icons.person_off_outlined
                        : Icons.badge_outlined,
                    color: selected ? Colors.white : AppColors.violetPrincipal,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: selected
                                ? Colors.white
                                : const Color(0xFF101529),
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: selected
                                ? Colors.white.withValues(alpha: 0.78)
                                : const Color(0xFF707792),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (selected)
                    const Icon(Icons.check_circle_rounded, color: Colors.white),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _memberName(EstablishmentMember member) {
  final name = member.fullName.trim();
  if (name.isNotEmpty) return name;
  return member.phone.trim().isEmpty ? 'Membre' : member.phone;
}

class _ArticlesSummaryCard extends StatelessWidget {
  const _ArticlesSummaryCard({required this.lines, required this.totalAmount});

  final List<LigneCommandeEntity> lines;
  final double totalAmount;

  static final _amountFormat = NumberFormat('#,##0', 'fr');

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.borderSubtle),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          if (lines.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Aucun article dans cette commande.',
                style: TextStyle(
                  color: Color(0xFF8A90A5),
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          else
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        line.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.zuriNavy,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 36,
                      child: Text(
                        '${line.quantity}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFF8A90A5),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 96,
                      child: Text(
                        '${_amountFormat.format(line.lineAmount)} FC',
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.zuriNavy,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: AppColors.borderSubtle),
          ),
          Row(
            children: [
              const Text(
                'Total',
                style: TextStyle(
                  color: AppColors.zuriNavy,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Spacer(),
              Text(
                '${_amountFormat.format(totalAmount)} FC',
                style: const TextStyle(
                  color: AppColors.zuriNavy,
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AddProductSheet extends ConsumerStatefulWidget {
  const _AddProductSheet({required this.commandeId, this.onEnvoiCreated});

  final String commandeId;
  final Future<void> Function(CommandeEnvoiEntity envoi)? onEnvoiCreated;

  @override
  ConsumerState<_AddProductSheet> createState() => _AddProductSheetState();
}

class _AddProductSheetState extends ConsumerState<_AddProductSheet> {
  final _searchController = TextEditingController();
  final Map<String, int> _selectedQuantities = {};
  String _query = '';
  String? _selectedCategory;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_selectedQuantities.isEmpty) return;
    final envoi = await ref
        .read(commandeControllerProvider.notifier)
        .submitEnvoi(
          commandeId: widget.commandeId,
          requests: [
            for (final entry in _selectedQuantities.entries)
              CommandeEnvoiRequest(produitId: entry.key, quantity: entry.value),
          ],
        );

    if (!mounted) return;
    final state = ref.read(commandeControllerProvider);
    if (state.hasError || envoi == null) return;
    Navigator.of(context).pop();
    await widget.onEnvoiCreated?.call(envoi);
  }

  @override
  Widget build(BuildContext context) {
    final produits = ref.watch(produitsProvider).valueOrNull ?? [];
    final state = ref.watch(commandeControllerProvider);
    final categories = _categoriesFor(produits);
    final activeCategory = _activeCategory(categories);
    final filtered = _filteredProducts(produits, activeCategory);
    final selectedCount = _selectedQuantities.values.fold<int>(
      0,
      (sum, quantity) => sum + quantity,
    );

    return SafeArea(
      top: false,
      child: FractionallySizedBox(
        heightFactor: 0.92,
        alignment: Alignment.bottomCenter,
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    18,
                    12,
                    18,
                    18 + MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  children: [
                    Center(
                      child: Container(
                        width: 48,
                        height: 5,
                        decoration: BoxDecoration(
                          color: const Color(0xFFD7DAE5),
                          borderRadius: BorderRadius.circular(100),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        _CircleActionButton(
                          icon: Icons.close_rounded,
                          onTap: () => Navigator.of(context).pop(),
                          iconSize: 30,
                        ),
                        const SizedBox(width: 16),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Text(
                                'Ajouter un produit',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppColors.zuriNavy,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              SizedBox(height: 6),
                              Text(
                                'Sélectionnez un produit à ajouter',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Color(0xFF8A90A5),
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 80),
                      ],
                    ),
                    const SizedBox(height: 28),
                    SizedBox(
                      height: 58,
                      child: TextField(
                        controller: _searchController,
                        onChanged: (value) => setState(() => _query = value),
                        decoration: InputDecoration(
                          hintText: 'Rechercher un produit...',
                          hintStyle: const TextStyle(
                            color: Color(0xFF7B819B),
                            fontSize: 17,
                            fontWeight: FontWeight.w500,
                          ),
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            color: Color(0xFF8A90A5),
                            size: 30,
                          ),
                          filled: true,
                          fillColor: Colors.white,
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: const BorderSide(
                              color: AppColors.borderSubtle,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: const BorderSide(
                              color: AppColors.zuriRed,
                            ),
                          ),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      height: 46,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        itemCount: categories.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (context, index) {
                          final category = categories[index];
                          final selected = category == activeCategory;
                          return _CategoryFilterChip(
                            label: category,
                            selected: selected,
                            onTap: () =>
                                setState(() => _selectedCategory = category),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 28),
                    const _SectionHeader(title: 'Tous les produits'),
                    const SizedBox(height: 12),
                    _AllProductsCard(
                      products: filtered,
                      selectedQuantities: _selectedQuantities,
                      disabled: state.isLoading,
                      onAdd: _incrementProduct,
                    ),
                  ],
                ),
              ),
              _AddProductFooter(
                selectedCount: selectedCount,
                isLoading: state.isLoading,
                onSubmit: selectedCount == 0 ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _incrementProduct(ProduitEntity produit) {
    setState(() {
      final current = _selectedQuantities[produit.id] ?? 0;
      if (produit.stockTrackingEnabled && current >= produit.stock) return;
      _selectedQuantities[produit.id] = current + 1;
    });
  }

  List<String> _categoriesFor(List<ProduitEntity> produits) {
    final values =
        produits
            .map((produit) => produit.categoryName?.trim())
            .whereType<String>()
            .where((name) => name.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    return ['Tous', ...values];
  }

  String _activeCategory(List<String> categories) {
    final selected = _selectedCategory;
    if (selected != null && categories.contains(selected)) return selected;
    return categories.first;
  }

  List<ProduitEntity> _filteredProducts(
    List<ProduitEntity> produits,
    String activeCategory,
  ) {
    final query = _query.trim().toLowerCase();
    final filtered = produits.where((produit) {
      final matchesCategory =
          activeCategory == 'Tous' || produit.categoryName == activeCategory;
      final matchesQuery =
          query.isEmpty ||
          produit.name.toLowerCase().contains(query) ||
          (produit.categoryName?.toLowerCase().contains(query) ?? false);
      return matchesCategory && matchesQuery;
    }).toList();
    filtered.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return filtered;
  }
}

class _CategoryFilterChip extends StatelessWidget {
  const _CategoryFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.chip),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: selected ? AppColors.zuriRed : const Color(0xFFF4F5F9),
          borderRadius: BorderRadius.circular(AppRadius.chip),
        ),
        child: Row(
          children: [
            Icon(
              label == 'Tous'
                  ? Icons.grid_view_rounded
                  : Icons.category_outlined,
              size: 21,
              color: selected ? Colors.white : AppColors.zuriNavy,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: selected ? Colors.white : AppColors.zuriNavy,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppColors.zuriNavy,
            fontSize: 20,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }
}

class _AllProductsCard extends StatelessWidget {
  const _AllProductsCard({
    required this.products,
    required this.selectedQuantities,
    required this.disabled,
    required this.onAdd,
  });

  final List<ProduitEntity> products;
  final Map<String, int> selectedQuantities;
  final bool disabled;
  final ValueChanged<ProduitEntity> onAdd;

  @override
  Widget build(BuildContext context) {
    if (products.isEmpty) {
      return const _NoProductsMessage(hasQuery: false);
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.borderSubtle),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          for (var index = 0; index < products.length; index++) ...[
            _CatalogProductTile(
              product: products[index],
              quantity: selectedQuantities[products[index].id] ?? 0,
              disabled: disabled,
              onAdd: () => onAdd(products[index]),
            ),
            if (index < products.length - 1)
              const Divider(height: 1, color: AppColors.borderSubtle),
          ],
        ],
      ),
    );
  }
}

class _CatalogProductTile extends StatelessWidget {
  const _CatalogProductTile({
    required this.product,
    required this.quantity,
    required this.disabled,
    required this.onAdd,
  });

  final ProduitEntity product;
  final int quantity;
  final bool disabled;
  final VoidCallback onAdd;

  static final _amountFormat = NumberFormat('#,##0', 'fr');

  @override
  Widget build(BuildContext context) {
    final canAdd =
        !disabled &&
        (!product.stockTrackingEnabled || quantity < product.stock);
    final stockLabel = product.stockTrackingEnabled
        ? 'Stock ${product.stock}'
        : 'Stock non suivi';

    return SizedBox(
      height: 92,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            _ProductThumb(label: product.name),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.zuriNavy,
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    product.categoryName ?? stockLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF8A90A5),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '${_amountFormat.format(product.price)} FC',
              style: TextStyle(
                color: !product.stockTrackingEnabled || product.stock > 0
                    ? AppColors.zuriRed
                    : const Color(0xFF9AA0B7),
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(width: 12),
            _RoundAddButton(enabled: canAdd, onTap: onAdd, quantity: quantity),
          ],
        ),
      ),
    );
  }
}

class _RoundAddButton extends StatelessWidget {
  const _RoundAddButton({
    required this.enabled,
    required this.onTap,
    required this.quantity,
  });

  final bool enabled;
  final VoidCallback onTap;
  final int quantity;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 46,
      height: 46,
      child: IconButton(
        tooltip: 'Ajouter',
        onPressed: enabled ? onTap : null,
        style: IconButton.styleFrom(
          backgroundColor: quantity > 0 ? AppColors.zuriRed : Colors.white,
          disabledBackgroundColor: const Color(0xFFF4F5F9),
          foregroundColor: quantity > 0 ? Colors.white : AppColors.zuriRed,
          disabledForegroundColor: const Color(0xFFB8BECF),
          side: BorderSide(
            color: quantity > 0 ? AppColors.zuriRed : const Color(0xFFDDE2EA),
          ),
          shape: const CircleBorder(),
        ),
        icon: quantity > 0
            ? Text(
                '$quantity',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                ),
              )
            : const Icon(Icons.add_rounded, size: 28),
      ),
    );
  }
}

class _NoProductsMessage extends StatelessWidget {
  const _NoProductsMessage({required this.hasQuery});

  final bool hasQuery;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Center(
        child: Text(
          hasQuery
              ? 'Aucun produit ne correspond à cette recherche.'
              : 'Aucun produit disponible dans cette catégorie.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFF8A90A5),
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _AddProductFooter extends StatelessWidget {
  const _AddProductFooter({
    required this.selectedCount,
    required this.isLoading,
    required this.onSubmit,
  });

  final int selectedCount;
  final bool isLoading;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 20,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$selectedCount produit${selectedCount > 1 ? 's' : ''} sélectionné${selectedCount > 1 ? 's' : ''}',
              style: const TextStyle(
                color: AppColors.zuriNavy,
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          SizedBox(
            height: 58,
            child: FilledButton(
              onPressed: isLoading ? null : onSubmit,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.zuriRed,
                foregroundColor: Colors.white,
                disabledBackgroundColor: AppColors.zuriRed.withValues(
                  alpha: 0.18,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 28),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: isLoading
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text(
                      'Ajouter à la commande',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  const _CircleActionButton({
    required this.icon,
    required this.onTap,
    required this.iconSize,
  });

  final IconData icon;
  final VoidCallback onTap;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 1,
      shadowColor: Colors.black.withValues(alpha: 0.12),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 64,
          height: 64,
          child: Icon(icon, size: iconSize, color: AppColors.zuriNavy),
        ),
      ),
    );
  }
}
