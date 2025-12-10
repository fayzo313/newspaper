import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:printing/printing.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import '../models/customer.dart';
import '../services/customer_service.dart';
import '../services/settings_service.dart';
import 'add_transaction_dialog.dart';

class CustomerDetailScreen extends StatefulWidget {
  final String customerId;

  const CustomerDetailScreen({
    super.key,
    required this.customerId,
  });

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen> {
  final CustomerService _customerService = CustomerService();
  final SettingsService _settingsService = SettingsService();

  Future<void> _updateCustomerDetails({
    required Customer customer,
    required double currentBalance,
  }) async {
    final nameController = TextEditingController(text: customer.name);
    final phoneController = TextEditingController(text: customer.phoneNumber);
    final dueController =
        TextEditingController(text: currentBalance.abs().toStringAsFixed(2));

    final isOwed = currentBalance > 0;

    final result = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Edit Customer'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneController,
                  decoration: const InputDecoration(
                    labelText: 'Phone Number',
                  ),
                  keyboardType: TextInputType.phone,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: dueController,
                  decoration: InputDecoration(
                    labelText: isOwed ? 'Due Amount (Rs)' : 'Pending Balance (Rs)',
                  ),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    if (result != true || !mounted) return;

    final newName = nameController.text.trim();
    final newPhone = phoneController.text.trim();
    final dueText = dueController.text.trim();

    double? newDue;
    if (dueText.isNotEmpty) {
      newDue = double.tryParse(dueText);
    }

    // Update name and phone first
    final updatedCustomer = customer.copyWith(
      name: newName.isEmpty ? customer.name : newName,
      phoneNumber: newPhone.isEmpty ? customer.phoneNumber : newPhone,
    );

    await _customerService.updateCustomer(updatedCustomer);

    // If due amount provided and valid, adjust balance via an opening balance transaction
    if (newDue != null) {
      // Treat entered value as "amount to pay" (positive = customer owes)
      final desiredBalance = newDue;
      final adjustment = desiredBalance - currentBalance;

      if (adjustment.abs() >= 0.01) {
        final adjustmentTransaction = Transaction(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          type: TransactionType.openingBalance,
          amount: adjustment,
          date: DateTime.now(),
          notes: 'Manual due adjustment',
        );
        await _addTransaction(adjustmentTransaction);
      }
    }
  }

  Future<void> _addTransaction(Transaction transaction) async {
    await _customerService.addTransaction(widget.customerId, transaction);
  }

  Future<void> _printBill({
    required Customer customer,
    required double balance,
    required double globalPrice,
  }) async {
    final isOwed = balance > 0;
    final totalBought = customer.totalNewspapersBought;
    final totalReturned = customer.totalNewspapersReturned;
    final currentPapers = totalBought - totalReturned;

    final pdf = pw.Document();

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'Newspaper Bill',
                style: pw.TextStyle(
                  fontSize: 24,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Divider(),
              pw.SizedBox(height: 8),
              pw.Text('Name: ${customer.name}',
                  style: const pw.TextStyle(fontSize: 14)),
              pw.Text('Phone: ${customer.phoneNumber}',
                  style: const pw.TextStyle(fontSize: 14)),
              pw.SizedBox(height: 16),
              pw.Text('Details',
                  style: pw.TextStyle(
                    fontSize: 18,
                    fontWeight: pw.FontWeight.bold,
                  )),
              pw.SizedBox(height: 8),
              pw.Text('Current Papers: $currentPapers'),
              pw.Text('Total Bought: $totalBought'),
              pw.Text('Returned: $totalReturned'),
              pw.Text(
                  'Price per Paper: Rs ${globalPrice.toStringAsFixed(2)}'),
              pw.Text(
                  'Total Cost: Rs ${(currentPapers * globalPrice).toStringAsFixed(2)}'),
              pw.SizedBox(height: 16),
              pw.Text(
                isOwed
                    ? 'Amount To Pay: Rs ${balance.abs().toStringAsFixed(2)}'
                    : 'Pending Balance: Rs ${balance.abs().toStringAsFixed(2)}',
                style: pw.TextStyle(
                  fontSize: 16,
                  fontWeight: pw.FontWeight.bold,
                  color: isOwed ? PdfColors.red : PdfColors.green,
                ),
              ),
              pw.SizedBox(height: 24),
              pw.Divider(),
              pw.SizedBox(height: 8),
              pw.Text(
                'Generated by Salam News Agency',
                style: const pw.TextStyle(fontSize: 10),
              ),
            ],
          );
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
    );
  }

  String _buildShareText({
    required Customer customer,
    required double balance,
    required double globalPrice,
  }) {
    final isOwed = balance > 0;
    final totalBought = customer.totalNewspapersBought;
    final totalReturned = customer.totalNewspapersReturned;
    final currentPapers = totalBought - totalReturned;

    final buffer = StringBuffer();
    buffer.writeln('Salam News Agency - Bill');
    buffer.writeln('---------------------');
    buffer.writeln('Name: ${customer.name}');
    buffer.writeln('Phone: ${customer.phoneNumber}');
    buffer.writeln('');
    buffer.writeln('Current Papers: $currentPapers');
    buffer.writeln('Total Bought: $totalBought');
    buffer.writeln('Returned: $totalReturned');
    buffer.writeln('Price per Paper: Rs ${globalPrice.toStringAsFixed(2)}');
    buffer.writeln('Total Cost: Rs ${(currentPapers * globalPrice).toStringAsFixed(2)}');
    buffer.writeln('');
    buffer.writeln(isOwed
        ? 'Amount To Pay: Rs ${balance.abs().toStringAsFixed(2)}'
        : 'Pending Balance: Rs ${balance.abs().toStringAsFixed(2)}');
    buffer.writeln('---------------------');
    buffer.writeln('Shared from Salam News Agency');

    return buffer.toString();
  }

  Future<void> _showAddTransactionDialog(TransactionType type) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => AddTransactionDialog(type: type),
    );

    if (result != null && mounted) {
      final transaction = Transaction(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        type: type,
        quantity: result['quantity'] as int? ?? 0,
        amount: result['amount'] as double? ?? 0.0,
        date: DateTime.now(),
        notes: result['notes'] as String?,
      );
      await _addTransaction(transaction);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<double>(
      stream: _settingsService.getNewspaperPriceStream(),
      builder: (context, priceSnapshot) {
        final globalPrice = priceSnapshot.data ?? 18.0;

        return StreamBuilder<Customer?>(
          stream: _customerService.getCustomerStream(widget.customerId),
          builder: (context, customerSnapshot) {
            if (customerSnapshot.connectionState == ConnectionState.waiting) {
              return Scaffold(
                appBar: AppBar(
                  title: const Text('Customer Details'),
                  backgroundColor: Colors.blue.shade700,
                  foregroundColor: Colors.white,
                ),
                body: const Center(child: CircularProgressIndicator()),
              );
            }

            if (customerSnapshot.hasError || !customerSnapshot.hasData) {
              return Scaffold(
                appBar: AppBar(
                  title: const Text('Customer Details'),
                  backgroundColor: Colors.blue.shade700,
                  foregroundColor: Colors.white,
                ),
                body: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 64,
                        color: Colors.red.shade300,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        customerSnapshot.hasError
                            ? 'Error loading customer'
                            : 'Customer not found',
                        style: TextStyle(color: Colors.red.shade700),
                      ),
                      const SizedBox(height: 8),
                      ElevatedButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Go Back'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final customer = customerSnapshot.data!;
            final balance = customer.getCurrentBalance(globalPrice);
            final isOwed = balance > 0;
            final totalBought = customer.totalNewspapersBought;
            final totalReturned = customer.totalNewspapersReturned;
            final currentPapers = totalBought - totalReturned;

            return Scaffold(
              appBar: AppBar(
                title: Text(customer.name),
                backgroundColor: Colors.blue.shade700,
                foregroundColor: Colors.white,
                actions: [
                  IconButton(
                    icon: const Icon(Icons.print),
                    tooltip: 'Print Bill',
                    onPressed: () => _printBill(
                      customer: customer,
                      balance: balance,
                      globalPrice: globalPrice,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.share),
                    tooltip: 'Share Bill',
                    onPressed: () async {
                      final text = _buildShareText(
                        customer: customer,
                        balance: balance,
                        globalPrice: globalPrice,
                      );
                      // Using share_plus plugin
                      // ignore: use_build_context_synchronously
                      await Share.share(text);
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit),
                    tooltip: 'Edit Customer',
                    onPressed: () =>
                        _updateCustomerDetails(customer: customer, currentBalance: balance),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed: () async {
                      final confirm = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Delete Customer'),
                          content: Text('Are you sure you want to delete ${customer.name}?'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: const Text('Cancel'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(context, true),
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.red,
                              ),
                              child: const Text('Delete'),
                            ),
                          ],
                        ),
                      );

                      if (confirm == true && mounted) {
                        await _customerService.deleteCustomer(customer.id);
                        if (!mounted) return;
                        Navigator.pop(context);
                      }
                    },
                  ),
                ],
              ),
              body: RefreshIndicator(
                onRefresh: () async {
                  // Force refresh by rebuilding
                  setState(() {});
                },
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: Column(
                    children: [
                      // Summary Card
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.all(16),
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: isOwed ? Colors.red.shade50 : Colors.green.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isOwed
                                ? Colors.red.shade200
                                : Colors.green.shade200,
                            width: 2,
                          ),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  isOwed ? Icons.arrow_upward : Icons.arrow_downward,
                                  size: 32,
                                  color: isOwed
                                      ? Colors.red.shade700
                                      : Colors.green.shade700,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  isOwed
                                      ? 'Amount Due'
                                      : 'Pending Balance',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: isOwed
                                        ? Colors.red.shade700
                                        : Colors.green.shade700,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Rs ${balance.abs().toStringAsFixed(2)}',
                              style: TextStyle(
                                fontSize: 36,
                                fontWeight: FontWeight.bold,
                                color: isOwed
                                    ? Colors.red.shade700
                                    : Colors.green.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Statistics
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: _StatCard(
                                icon: Icons.newspaper,
                                label: 'Current Papers',
                                value: currentPapers.toString(),
                                color: Colors.blue,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _StatCard(
                                icon: Icons.shopping_cart,
                                label: 'Total Bought',
                                value: totalBought.toString(),
                                color: Colors.orange,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _StatCard(
                                icon: Icons.undo,
                                label: 'Returned',
                                value: totalReturned.toString(),
                                color: Colors.purple,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 16),

                      // Payment Info
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Payment Summary',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                _InfoRow(
                                  label: 'Total Payment Received',
                                  value: 'Rs ${customer.totalPaymentReceived.toStringAsFixed(2)}',
                                  color: Colors.green,
                                ),
                                const SizedBox(height: 8),
                                _InfoRow(
                                  label: 'Total Cost',
                                  value: 'Rs ${(currentPapers * globalPrice).toStringAsFixed(2)}',
                                  color: Colors.blue,
                                ),
                                const SizedBox(height: 8),
                                _InfoRow(
                                  label: 'Price per Paper',
                                  value: 'Rs ${globalPrice.toStringAsFixed(2)}',
                                  color: Colors.grey,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 16),

                      // Action Buttons
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          children: [
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: () => _showAddTransactionDialog(
                                  TransactionType.purchase,
                                ),
                                icon: const Icon(Icons.add_shopping_cart),
                                label: const Text('Purchase Paper'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.orange,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 16),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: () => _showAddTransactionDialog(
                                  TransactionType.return_,
                                ),
                                icon: const Icon(Icons.undo),
                                label: const Text('Return Papers'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.purple,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 16),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: () => _showAddTransactionDialog(
                                  TransactionType.payment,
                                ),
                                icon: const Icon(Icons.payment),
                                label: const Text('Receive Payment'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.green,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 16),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 16),

                      // Transactions List
                      if (customer.transactions.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            children: [
                              const Text(
                                'Transaction History',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                '${customer.transactions.length} transactions',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Colors.grey.shade600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: customer.transactions.length,
                          itemBuilder: (context, index) {
                            final transaction = customer.transactions[
                              customer.transactions.length - 1 - index
                            ];
                            return _TransactionTile(transaction: transaction);
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(height: 8),
            Text(
              value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: Colors.grey.shade600,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _InfoRow({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Colors.grey.shade700,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _TransactionTile extends StatelessWidget {
  final Transaction transaction;

  const _TransactionTile({required this.transaction});

  @override
  Widget build(BuildContext context) {
    IconData icon;
    Color color;
    String title;
    String subtitle;

    switch (transaction.type) {
      case TransactionType.purchase:
        icon = Icons.add_shopping_cart;
        color = Colors.orange;
        title = 'Purchased ${transaction.quantity} papers';
        subtitle = 'Purchase';
        break;
      case TransactionType.return_:
        icon = Icons.undo;
        color = Colors.purple;
        title = 'Returned ${transaction.quantity} papers';
        subtitle = 'Return';
        break;
      case TransactionType.payment:
        icon = Icons.payment;
        color = Colors.green;
        title = 'Payment: Rs ${transaction.amount.toStringAsFixed(2)}';
        subtitle = 'Payment';
        break;
      case TransactionType.openingBalance:
        icon = Icons.account_balance_wallet;
        color = transaction.amount >= 0 ? Colors.teal : Colors.red;
        title = transaction.amount >= 0
            ? 'Pending Balance (Paid): Rs ${transaction.amount.toStringAsFixed(2)}'
            : 'Pending Balance (To Pay): Rs ${transaction.amount.abs().toStringAsFixed(2)}';
        subtitle = 'Pending Balance';
        break;
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.2),
          child: Icon(icon, color: color),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(subtitle),
            Text(
              '${transaction.date.day}/${transaction.date.month}/${transaction.date.year} ${transaction.date.hour}:${transaction.date.minute.toString().padLeft(2, '0')}',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey.shade600,
              ),
            ),
            if (transaction.notes != null && transaction.notes!.isNotEmpty)
              Text(
                transaction.notes!,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade600,
                  fontStyle: FontStyle.italic,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
