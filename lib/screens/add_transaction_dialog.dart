import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/customer.dart';

class AddTransactionDialog extends StatefulWidget {
  final TransactionType type;
  final Customer? customer;
  final double? globalPrice;

  const AddTransactionDialog({
    super.key,
    required this.type,
    this.customer,
    this.globalPrice,
  });

  @override
  State<AddTransactionDialog> createState() => _AddTransactionDialogState();
}

class _AddTransactionDialogState extends State<AddTransactionDialog> {
  final _formKey = GlobalKey<FormState>();
  final _quantityController = TextEditingController();
  final _amountController = TextEditingController();
  final _notesController = TextEditingController();

  @override
  void dispose() {
    _quantityController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  Future<void> _sendBillViaSMS(String message, String phoneNumber) async {
    try {
      final cleanPhone = phoneNumber.replaceAll(RegExp(r'[^\d+]'), '');

      final Uri smsUri = Uri.parse(
        'sms:$cleanPhone?body=${Uri.encodeComponent(message)}',
      );

      if (await canLaunchUrl(smsUri)) {
        await launchUrl(smsUri, mode: LaunchMode.externalApplication);
      } else {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('SMS app not available')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to open SMS: $e')),
      );
    }
  }

  Future<void> _sendBillViaWhatsApp(String message, String phoneNumber) async {
    try {
      String cleanPhone = phoneNumber.replaceAll(RegExp(r'[^\d]'), '');

      // Pakistan-friendly handling
      if (cleanPhone.startsWith('0')) {
        cleanPhone = '92${cleanPhone.substring(1)}';
      }

      final whatsappUrl = Uri.parse(
        'https://wa.me/$cleanPhone?text=${Uri.encodeComponent(message)}',
      );

      if (await canLaunchUrl(whatsappUrl)) {
        await launchUrl(whatsappUrl, mode: LaunchMode.externalApplication);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('WhatsApp is not installed')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to open WhatsApp: $e')),
        );
      }
    }
  }

  // ✅ CURRENT DAY BILL ONLY
  String _buildPaymentBillMessage(double paymentAmount) {
    if (widget.customer == null || widget.globalPrice == null) {
      return '*Salam News Agency*\n\n'
          'Today Payment Receipt\n'
          'Amount Received: Rs ${paymentAmount.toStringAsFixed(2)}\n\n'
          'Thank you for your payment!';
    }

    final customer = widget.customer!;
    final globalPrice = widget.globalPrice!;
    final now = DateTime.now();

    int todayBought = 0;
    int todayReturned = 0;
    double todayPreviousPayments = 0.0;
    double todayOpeningAdjustments = 0.0;

    for (final t in customer.transactions) {
      if (!_isSameDay(t.date, now)) continue;

      switch (t.type) {
        case TransactionType.purchase:
          todayBought += t.quantity;
          break;
        case TransactionType.return_:
          todayReturned += t.quantity;
          break;
        case TransactionType.payment:
          todayPreviousPayments += t.amount;
          break;
        case TransactionType.openingBalance:
          todayOpeningAdjustments += t.amount;
          break;
      }
    }

    final todayNetPapers = todayBought - todayReturned;
    final todayCost = todayNetPapers * globalPrice;

    // include this new payment also
    final todayTotalPaymentsIncludingThis = todayPreviousPayments + paymentAmount;

    // Formula same style as your app:
    // totalCost + opening - payments
    final todayBalance =
        todayCost + todayOpeningAdjustments - todayTotalPaymentsIncludingThis;

    final isOwed = todayBalance > 0;

    final buffer = StringBuffer();
    buffer.writeln('*Salam News Agency*');
    buffer.writeln('Today Payment Receipt');
    buffer.writeln('══════════════════════');
    buffer.writeln('Name: ${customer.name}');
    buffer.writeln('Phone: ${customer.phoneNumber}');
    buffer.writeln('');
    buffer.writeln('Today Summary:');
    buffer.writeln('Today Papers: $todayNetPapers');
    buffer.writeln('Bought Today: $todayBought');
    buffer.writeln('Returned Today: $todayReturned');
    buffer.writeln('Price per Paper: Rs ${globalPrice.toStringAsFixed(2)}');
    buffer.writeln('Today Cost: Rs ${todayCost.toStringAsFixed(2)}');
    buffer.writeln('');
    buffer.writeln('Payment Details:');
    buffer.writeln('Received Now: Rs ${paymentAmount.toStringAsFixed(2)}');
    buffer.writeln(
      'Today Total Received: Rs ${todayTotalPaymentsIncludingThis.toStringAsFixed(2)}',
    );
    buffer.writeln('');
    buffer.writeln(
      isOwed
          ? 'Today Remaining To Pay: Rs ${todayBalance.abs().toStringAsFixed(2)}'
          : 'Today Extra/Paid Balance: Rs ${todayBalance.abs().toStringAsFixed(2)}',
    );
    buffer.writeln('');
    buffer.writeln(
      'Date: ${now.day}/${now.month}/${now.year} '
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
    );
    buffer.writeln('══════════════════════');
    buffer.writeln('Thank you!');

    return buffer.toString();
  }

  Future<void> _showSendBillDialog(double amount) async {
    if (widget.customer == null || widget.customer!.phoneNumber.isEmpty) {
      Navigator.pop(context, {
        'amount': amount,
        'notes': _notesController.text.trim().isEmpty
            ? null
            : _notesController.text.trim(),
      });
      return;
    }

    final message = _buildPaymentBillMessage(amount);
    final phoneNumber = widget.customer!.phoneNumber;

    if (!mounted) return;

    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Send Today Bill'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('How would you like to send today bill?'),
            const SizedBox(height: 16),
            Text(
              'To: ${widget.customer!.phoneNumber}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade700,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'cancel'),
            child: const Text('Skip'),
          ),
          TextButton.icon(
            onPressed: () => Navigator.pop(context, 'sms'),
            icon: const Icon(Icons.sms),
            label: const Text('SMS'),
          ),
          TextButton.icon(
            onPressed: () => Navigator.pop(context, 'whatsapp'),
            icon: const Icon(Icons.chat),
            label: const Text('WhatsApp'),
          ),
        ],
      ),
    );

    if (result == 'sms') {
      await _sendBillViaSMS(message, phoneNumber);
    } else if (result == 'whatsapp') {
      await _sendBillViaWhatsApp(message, phoneNumber);
    }

    Navigator.pop(context, {
      'amount': amount,
      'notes': _notesController.text.trim().isEmpty
          ? null
          : _notesController.text.trim(),
    });
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final result = <String, dynamic>{};

    if (widget.type == TransactionType.payment) {
      final amount = double.tryParse(_amountController.text) ?? 0.0;
      result['amount'] = amount;

      _showSendBillDialog(amount);
      return;
    } else {
      result['quantity'] = int.tryParse(_quantityController.text) ?? 0;
    }

    result['notes'] = _notesController.text.trim().isEmpty
        ? null
        : _notesController.text.trim();

    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final isPayment = widget.type == TransactionType.payment;
    final title = isPayment
        ? 'Receive Payment'
        : widget.type == TransactionType.purchase
        ? 'Purchase Paper'
        : 'Return Papers';

    return Dialog(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 24),
                if (isPayment)
                  TextFormField(
                    controller: _amountController,
                    decoration: const InputDecoration(
                      labelText: 'Payment Amount (Rs)',
                      prefixText: 'Rs ',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Please enter amount';
                      }
                      final amount = double.tryParse(value);
                      if (amount == null || amount <= 0) {
                        return 'Please enter a valid amount';
                      }
                      return null;
                    },
                  )
                else
                  TextFormField(
                    controller: _quantityController,
                    decoration: InputDecoration(
                      labelText: widget.type == TransactionType.purchase
                          ? 'Number of Newspapers'
                          : 'Number of Newspapers Returned',
                      prefixIcon: const Icon(Icons.numbers),
                      border: const OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.number,
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Please enter quantity';
                      }
                      final quantity = int.tryParse(value);
                      if (quantity == null) {
                        return 'Please enter a valid quantity';
                      }
                      if (widget.type == TransactionType.return_) {
                        if (quantity < 0) {
                          return 'Please enter a valid quantity (0 or more)';
                        }
                      } else {
                        if (quantity <= 0) {
                          return 'Please enter a valid quantity';
                        }
                      }
                      return null;
                    },
                  ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _notesController,
                  decoration: const InputDecoration(
                    labelText: 'Notes (Optional)',
                    prefixIcon: Icon(Icons.note),
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 2,
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isPayment
                            ? Colors.green
                            : widget.type == TransactionType.purchase
                            ? Colors.orange
                            : Colors.purple,
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}