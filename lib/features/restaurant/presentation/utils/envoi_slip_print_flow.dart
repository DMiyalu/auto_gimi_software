import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/routes.dart';
import '../../../establishment/presentation/providers/establishment_providers.dart';
import '../../../printing/data/services/bluetooth_printer_service.dart';
import '../../../printing/domain/entities/order_slip_data.dart';
import '../../../printing/presentation/providers/printer_providers.dart';
import '../../domain/entities/commande_entity.dart';
import '../../domain/entities/commande_envoi_entity.dart';
import '../providers/commande_providers.dart';

/// Imprime le bon (commande / modification / annulation) d'un envoi validé
/// sur l'imprimante de cet appareil — celui du gérant ou du propriétaire —
/// puis marque l'envoi comme imprimé. En cas d'échec, l'envoi reste
/// « à imprimer » et peut être réimprimé depuis l'onglet Commandes.
///
/// Retourne `true` si le bon a été imprimé.
Future<bool> printEnvoiSlip(
  BuildContext context,
  WidgetRef ref, {
  required CommandeEnvoiEntity envoi,
  required CommandeEntity commande,
}) async {
  if (!envoi.isValidated || envoi.items.isEmpty) return false;
  if (!ref.read(canValidateOrderLinesProvider)) return false;

  final messenger = ScaffoldMessenger.of(context);
  final establishment = ref.read(currentEstablishmentProvider).valueOrNull;
  final members = ref.read(establishmentMembersProvider).valueOrNull ?? [];
  String? nameOf(String? uid) {
    if (uid == null) return null;
    for (final member in members) {
      if (member.uid == uid) return member.fullName;
    }
    return null;
  }

  final data = OrderSlipData(
    title: commandeEnvoiSlipTitle(envoi.type),
    establishmentName: establishment?.name ?? '',
    reference: commande.reference,
    envoiNumber: envoi.number,
    tableLabel: commande.context,
    serverName:
        nameOf(envoi.createdByMemberId) ?? nameOf(commande.servedByMemberId),
    validatedByName: envoi.validatedByMemberId == envoi.createdByMemberId
        ? null
        : nameOf(envoi.validatedByMemberId),
    date: envoi.validatedAt ?? envoi.createdAt,
    lines: [
      for (final item in envoi.items)
        OrderSlipLine(label: item.label, quantity: item.quantity),
    ],
  );

  String? errorMessage;
  var offerSettings = false;
  try {
    await ref.read(orderSlipPrinterServiceProvider).printSlip(data);
    await ref
        .read(commandeControllerProvider.notifier)
        .markEnvoiPrinted(envoiId: envoi.id);
  } on BluetoothPrinterException catch (error) {
    errorMessage = error.message;
    offerSettings = error.message.contains('Aucune imprimante');
  } catch (error) {
    errorMessage = 'Impression du bon impossible : $error';
  }

  if (errorMessage == null) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '${data.title[0]}${data.title.substring(1).toLowerCase()} imprimé.',
        ),
      ),
    );
    return true;
  }

  messenger.showSnackBar(
    SnackBar(
      content: Text(
        '$errorMessage\nLe bon pourra être réimprimé depuis l’onglet Commandes.',
      ),
      action: offerSettings && context.mounted
          ? SnackBarAction(
              label: 'Configurer',
              onPressed: () => context.push(Routes.printerSettings),
            )
          : null,
    ),
  );
  return false;
}
