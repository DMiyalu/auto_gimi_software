import '../../domain/entities/order_slip_data.dart';
import 'bluetooth_printer_service.dart';
import 'order_slip_ticket_builder.dart';

/// Imprime un bon de commande sur l'imprimante Bluetooth de cet appareil.
class OrderSlipPrinterService {
  const OrderSlipPrinterService({
    required BluetoothPrinterService bluetoothService,
    OrderSlipTicketBuilder ticketBuilder = const OrderSlipTicketBuilder(),
  }) : _bluetoothService = bluetoothService,
       _ticketBuilder = ticketBuilder;

  final BluetoothPrinterService _bluetoothService;
  final OrderSlipTicketBuilder _ticketBuilder;

  Future<void> printSlip(OrderSlipData data) async {
    await _bluetoothService.ensureConnectedToSelectedPrinter();
    final bytes = await _ticketBuilder.build(data);
    final sent = await _bluetoothService.sendBytes(bytes);
    if (!sent) {
      throw const BluetoothPrinterException(
        'L’imprimante n’a pas confirmé la réception du bon.',
      );
    }
  }
}
