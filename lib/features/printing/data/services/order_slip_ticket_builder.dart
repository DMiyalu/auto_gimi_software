import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:intl/intl.dart';

import '../../domain/entities/order_slip_data.dart';

/// Génère les octets ESC/POS d'un bon de commande (58mm) : table, serveur,
/// produits et quantités, sans montants — destiné au service / cuisine.
class OrderSlipTicketBuilder {
  const OrderSlipTicketBuilder();

  static final _dateFormat = DateFormat('dd/MM/yyyy HH:mm');

  Future<List<int>> build(OrderSlipData data) async {
    final profile = await CapabilityProfile.load();
    final generator = Generator(PaperSize.mm58, profile);
    final bytes = <int>[];

    bytes.addAll(generator.setGlobalCodeTable('CP1252'));
    bytes.addAll(
      generator.text(
        _text(data.establishmentName),
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(
      generator.text(
        _text(data.title),
        styles: const PosStyles(
          align: PosAlign.center,
          bold: true,
          height: PosTextSize.size2,
        ),
      ),
    );
    bytes.addAll(generator.hr());

    final table = data.tableLabel?.trim();
    if (table != null && table.isNotEmpty) {
      bytes.addAll(
        generator.text(
          _text(table.toUpperCase()),
          styles: const PosStyles(
            align: PosAlign.center,
            bold: true,
            height: PosTextSize.size2,
            width: PosTextSize.size2,
          ),
        ),
      );
    }
    bytes.addAll(
      generator.text(_text('${data.reference} - Envoi n°${data.envoiNumber}')),
    );
    bytes.addAll(generator.text(_dateFormat.format(data.date)));
    if (data.serverName != null && data.serverName!.isNotEmpty) {
      bytes.addAll(generator.text(_text('Serveur : ${data.serverName}')));
    }
    if (data.validatedByName != null && data.validatedByName!.isNotEmpty) {
      bytes.addAll(
        generator.text(_text('Validé par : ${data.validatedByName}')),
      );
    }
    bytes.addAll(generator.hr());

    for (final line in data.lines) {
      final qty = '${line.quantity}';
      bytes.addAll(
        generator.row([
          PosColumn(
            text: _text(qty),
            width: 2,
            styles: const PosStyles(bold: true, height: PosTextSize.size2),
          ),
          PosColumn(
            text: _text(line.label),
            width: 10,
            styles: const PosStyles(bold: true, height: PosTextSize.size2),
          ),
        ]),
      );
    }

    bytes.addAll(generator.hr());
    bytes.addAll(generator.feed(2));
    bytes.addAll(generator.cut());
    return bytes;
  }

  static String _text(String value) {
    return value
        .replaceAll(' ', ' ')
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .replaceAll('…', '...')
        .replaceAll('œ', 'oe')
        .replaceAll('Œ', 'OE');
  }
}
