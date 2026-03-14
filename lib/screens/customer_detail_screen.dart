// customer_detail_screen.dart
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart' hide Transaction;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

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

  // =======================
  // TODAY HELPERS
  // =======================
  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  ({int bought, int returned}) _getTodayPaperStats(Customer customer) {
    final now = DateTime.now();
    int bought = 0;
    int returned = 0;

    for (final t in customer.transactions) {
      if (!_isSameDay(t.date, now)) continue;

      if (t.type == TransactionType.purchase) {
        bought += t.quantity;
      } else if (t.type == TransactionType.return_) {
        returned += t.quantity;
      }
    }

    return (bought: bought, returned: returned);
  }

  double _getTodayPaymentReceived(Customer customer) {
    final now = DateTime.now();
    double total = 0.0;

    for (final t in customer.transactions) {
      if (_isSameDay(t.date, now) && t.type == TransactionType.payment) {
        total += t.amount;
      }
    }

    return total;
  }



  // =======================
  // SHARE (WHATSAPP / SMS)
  // =======================
  Future<void> _shareOnWhatsApp({
    required String phoneNumber,
    required String message,
  }) async {
    try {
      String cleanPhone = phoneNumber.replaceAll(RegExp(r'[^\d]'), '');

      if (cleanPhone.startsWith('0')) {
        cleanPhone = '92${cleanPhone.substring(1)}';
      }

      final uri = Uri.parse(
        'https://wa.me/$cleanPhone?text=${Uri.encodeComponent(message)}',
      );

      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to open WhatsApp')),
      );
    }
  }

  Future<void> _shareAsSms({
    required String phoneNumber,
    required String message,
  }) async {
    try {
      final cleanPhone = phoneNumber.replaceAll(RegExp(r'[^\d+]'), '');

      final uri = Uri(
        scheme: 'sms',
        path: cleanPhone,
        queryParameters: <String, String>{
          'body': message,
        },
      );

      await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to open SMS: $e')),
      );
    }
  }

  // =======================
  // EDIT CUSTOMER
  // =======================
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
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneController,
                  decoration: const InputDecoration(labelText: 'Phone Number'),
                  keyboardType: TextInputType.phone,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: dueController,
                  decoration: InputDecoration(
                    labelText:
                    isOwed ? 'Due Amount (Rs)' : 'Pending Balance (Rs)',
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

    nameController.dispose();
    phoneController.dispose();
    dueController.dispose();

    final updatedCustomer = customer.copyWith(
      name: newName.isEmpty ? customer.name : newName,
      phoneNumber: newPhone.isEmpty ? customer.phoneNumber : newPhone,
    );

    await _customerService.updateCustomer(updatedCustomer);

    if (newDue != null) {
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

  // =======================
  // TRANSACTIONS
  // =======================
  Future<void> _addTransaction(Transaction transaction) async {
    await _customerService.addTransaction(widget.customerId, transaction);
  }

  Future<void> _showAddTransactionDialog(TransactionType type) async {
    final customerSnapshot =
    _customerService.getCustomerStream(widget.customerId);
    final priceSnapshot = _settingsService.getNewspaperPriceStream();

    final customer = await customerSnapshot.first;
    final globalPrice = await priceSnapshot.first;

    if (!mounted) return;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => AddTransactionDialog(
        type: type,
        customer: customer,
        globalPrice: globalPrice,
      ),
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

  Future<void> _editTransaction({
    required Customer customer,
    required Transaction transaction,
  }) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => _EditTransactionDialog(transaction: transaction),
    );

    if (result == null) return;

    final updated = Transaction(
      id: transaction.id,
      type: transaction.type,
      date: transaction.date,
      quantity: result['quantity'] as int? ?? transaction.quantity,
      amount: result['amount'] as double? ?? transaction.amount,
      notes: result['notes'] as String?,
    );

    try {
      final docRef =
      FirebaseFirestore.instance.collection('customers').doc(customer.id);
      final doc = await docRef.get();
      if (!doc.exists) throw Exception('Customer not found');

      final data = doc.data()!;
      final txList = (data['transactions'] as List<dynamic>?)
          ?.map((e) => Transaction.fromJson(e as Map<String, dynamic>))
          .toList() ??
          [];

      final index = txList.indexWhere((t) => t.id == transaction.id);
      if (index == -1) throw Exception('Transaction not found');

      txList[index] = updated;

      await docRef.update({
        'transactions': txList.map((t) => t.toJson()).toList(),
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Transaction updated'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // =======================
  // PRINT BILL (PDF)
  // =======================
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
              pw.Text(
                'Details',
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Text('Current Papers: $currentPapers'),
              pw.Text('Total Bought: $totalBought'),
              pw.Text('Returned: $totalReturned'),
              pw.Text('Price per Paper: Rs ${globalPrice.toStringAsFixed(2)}'),
              pw.Text(
                'Total Cost: Rs ${(currentPapers * globalPrice).toStringAsFixed(2)}',
              ),
              pw.Text(
                'Total Payment Received: Rs ${customer.totalPaymentReceived.toStringAsFixed(2)}',
              ),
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
                style: pw.TextStyle(
                  fontSize: 22,
                  fontWeight: pw.FontWeight.bold,
                  letterSpacing: 1.5,
                ),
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

  // =======================
  // SHARE BILL TEXT (today + overall remaining)
  // =======================
  String _buildShareText({
    required Customer customer,
    required double balance,
    required double globalPrice,
  }) {
    final now = DateTime.now();

    int todayBought = 0;
    int todayReturned = 0;
    double todayPreviousPayments = 0.0;
    double todayOpeningAdjustments = 0.0;

    for (final t in customer.transactions) {
      final sameDay =
          t.date.year == now.year &&
              t.date.month == now.month &&
              t.date.day == now.day;

      if (!sameDay) continue;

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
    final todayBalance =
        todayCost + todayOpeningAdjustments - todayPreviousPayments;
    final isTodayOwed = todayBalance > 0;
    final isTotalOwed = balance > 0;

    final buffer = StringBuffer();
    buffer.writeln('*Salam News Agency*');
    buffer.writeln('Today Bill');
    buffer.writeln('---------------------');
    buffer.writeln('Name: ${customer.name}');
    buffer.writeln('Phone: ${customer.phoneNumber}');
    buffer.writeln('');
    buffer.writeln('Today Papers: $todayNetPapers');
    buffer.writeln('Bought Today: $todayBought');
    buffer.writeln('Returned Today: $todayReturned');
    buffer.writeln('Price per Paper: Rs ${globalPrice.toStringAsFixed(2)}');
    buffer.writeln('Today Cost: Rs ${todayCost.toStringAsFixed(2)}');
    buffer.writeln(
      'Today Payment Received: Rs ${todayPreviousPayments.toStringAsFixed(2)}',
    );
    buffer.writeln(
      isTodayOwed
          ? 'Today Remaining To Pay: Rs ${todayBalance.abs().toStringAsFixed(2)}'
          : 'Today Extra/Paid Balance: Rs ${todayBalance.abs().toStringAsFixed(2)}',
    );
    buffer.writeln('');
    buffer.writeln('=====================');
    buffer.writeln(
      isTotalOwed
          ? '*Total Remaining Payment: Rs ${balance.abs().toStringAsFixed(2)}*'
          : '*Total Advance/Paid Balance: Rs ${balance.abs().toStringAsFixed(2)}*',
    );
    buffer.writeln('=====================');
    buffer.writeln('');
    buffer.writeln(
      'Date: ${now.day}/${now.month}/${now.year} '
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
    );
    buffer.writeln('---------------------');
    buffer.writeln('Shared from *Salam News Agency*');

    return buffer.toString();
  }

  // ===========================================================
  // MONTH PICKER + SHARE MONTHLY TABLE
  // ===========================================================
  Future<DateTime?> _pickMonth(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year, now.month, now.day),
      helpText: 'Select any date in the month',
    );

    if (picked == null) return null;
    return DateTime(picked.year, picked.month, 1);
  }

  Future<void> _shareMonthlyHistory({
    required Customer customer,
    required double globalPrice,
  }) async {
    final monthStart = await _pickMonth(context);
    if (monthStart == null) return;

    final monthEnd = DateTime(monthStart.year, monthStart.month + 1, 1);

    final monthlyTx = customer.transactions.where((t) {
      return (t.date.isAtSameMomentAs(monthStart) || t.date.isAfter(monthStart)) &&
          t.date.isBefore(monthEnd);
    }).toList();

    if (monthlyTx.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No transactions found in selected month')),
      );
      return;
    }

    monthlyTx.sort((a, b) => a.date.compareTo(b.date));

    final pdfBytes = await _generateMonthlyDetailedTablePdf(
      customer: customer,
      globalPrice: globalPrice,
      monthStart: monthStart,
      transactions: monthlyTx,
    );

    final tempDir = await getTemporaryDirectory();
    final monthLabel = DateFormat('yyyy_MM').format(monthStart);
    final safeName = customer.name.replaceAll(RegExp(r'[^\w\s-]'), '').trim();
    final file = File(
      '${tempDir.path}/${safeName.isEmpty ? "customer" : safeName}_monthly_table_$monthLabel.pdf',
    );

    await file.writeAsBytes(pdfBytes);

    await Share.shareXFiles(
      [XFile(file.path)],
      subject: 'Monthly Table - ${customer.name}',
      text:
      'Monthly table for ${customer.name} (${DateFormat('MMMM yyyy').format(monthStart)})',
    );
  }

  Future<Uint8List> _generateMonthlyDetailedTablePdf({
    required Customer customer,
    required double globalPrice,
    required DateTime monthStart,
    required List<Transaction> transactions,
  }) async {
    final pdf = pw.Document();
    final monthTitle = DateFormat('MMMM yyyy').format(monthStart);

    double runningBalance = 0.0;

    pw.Widget cell(
        String text, {
          bool header = false,
          bool center = false,
          PdfColor? textColor,
          PdfColor? bgColor,
        }) {
      return pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        alignment: center ? pw.Alignment.center : pw.Alignment.centerLeft,
        color: bgColor,
        child: pw.Text(
          text,
          textAlign: center ? pw.TextAlign.center : pw.TextAlign.left,
          style: pw.TextStyle(
            fontSize: 9,
            fontWeight: header ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: textColor ?? (header ? PdfColors.white : PdfColors.black),
          ),
        ),
      );
    }

    final rows = <pw.TableRow>[];

    rows.add(
      pw.TableRow(
        children: [
          cell('Name', header: true, bgColor: PdfColors.blue700),
          cell('No. Paper', header: true, center: true, bgColor: PdfColors.blue700),
          cell('Received', header: true, center: true, bgColor: PdfColors.blue700),
          cell('Return', header: true, center: true, bgColor: PdfColors.blue700),
          cell('Pending', header: true, center: true, bgColor: PdfColors.blue700),
        ],
      ),
    );

    for (int i = 0; i < transactions.length; i++) {
      final t = transactions[i];

      int papers = 0;
      int returned = 0;
      double received = 0.0;

      switch (t.type) {
        case TransactionType.purchase:
          papers = t.quantity;
          runningBalance += (t.quantity * globalPrice);
          break;
        case TransactionType.return_:
          returned = t.quantity;
          runningBalance -= (t.quantity * globalPrice);
          break;
        case TransactionType.payment:
          received = t.amount;
          runningBalance -= t.amount;
          break;
        case TransactionType.openingBalance:
          runningBalance += t.amount;
          break;
      }

      final pendingAbs = runningBalance.abs();
      final pendingLabel = runningBalance > 0 ? 'To Pay' : 'Paid';
      final pendingColor =
      runningBalance > 0 ? PdfColors.red700 : PdfColors.green700;

      rows.add(
        pw.TableRow(
          decoration: pw.BoxDecoration(
            color: i.isEven ? PdfColors.white : PdfColors.grey100,
          ),
          children: [
            cell(customer.name),
            cell(papers == 0 ? '-' : '$papers', center: true),
            cell(received == 0 ? '-' : 'Rs ${received.toStringAsFixed(0)}',
                center: true),
            cell(returned == 0 ? '-' : '$returned', center: true),
            cell(
              'Rs ${pendingAbs.toStringAsFixed(0)} ($pendingLabel)',
              center: true,
              textColor: pendingColor,
            ),
          ],
        ),
      );
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => [
          pw.Text(
            'SALAM NEWS AGENCY',
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            'Monthly Transaction Table',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.Text('Customer: ${customer.name}'),
          pw.Text('Phone: ${customer.phoneNumber}'),
          pw.Text('Month: $monthTitle'),
          pw.Text('Price per Paper: Rs ${globalPrice.toStringAsFixed(2)}'),
          pw.SizedBox(height: 12),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.blue700, width: 1.1),
            columnWidths: {
              0: const pw.FixedColumnWidth(150),
              1: const pw.FixedColumnWidth(80),
              2: const pw.FixedColumnWidth(100),
              3: const pw.FixedColumnWidth(80),
              4: const pw.FixedColumnWidth(120),
            },
            children: rows,
          ),
          pw.SizedBox(height: 14),
          pw.Text(
            'Generated on: ${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())}',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ),
    );

    return pdf.save();
  }

  // =======================
  // UI
  // =======================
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
                      Icon(Icons.error_outline,
                          size: 64, color: Colors.red.shade300),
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

            // ✅ TODAY STATS
            final todayStats = _getTodayPaperStats(customer);
            final totalBoughtToday = todayStats.bought;
            final totalReturnedToday = todayStats.returned;
            final currentPapersToday = totalBoughtToday - totalReturnedToday;

            // ✅ TODAY PAYMENT SUMMARY
            final todayPaymentReceived = _getTodayPaymentReceived(customer);
            final todayCost = currentPapersToday * globalPrice;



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

                      final choice = await showDialog<String>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Share Bill'),
                          content: Text('Send bill to ${customer.phoneNumber}?'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context, 'cancel'),
                              child: const Text('Cancel'),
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

                      if (choice == 'sms') {
                        await _shareAsSms(
                          phoneNumber: customer.phoneNumber,
                          message: text,
                        );
                      } else if (choice == 'whatsapp') {
                        await _shareOnWhatsApp(
                          phoneNumber: customer.phoneNumber,
                          message: text,
                        );
                      }
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit),
                    tooltip: 'Edit Customer',
                    onPressed: () => _updateCustomerDetails(
                      customer: customer,
                      currentBalance: balance,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed: () async {
                      final confirm = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Delete Customer'),
                          content: Text(
                            'Are you sure you want to delete ${customer.name}?',
                          ),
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
                onRefresh: () async => setState(() {}),
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: Column(
                    children: [
                      // Summary Card (overall balance)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.all(16),
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: isOwed ? Colors.red.shade50 : Colors.green.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isOwed ? Colors.red.shade200 : Colors.green.shade200,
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
                                  color: isOwed ? Colors.red.shade700 : Colors.green.shade700,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  isOwed ? 'Amount Due' : 'Pending Balance',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: isOwed ? Colors.red.shade700 : Colors.green.shade700,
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
                                color: isOwed ? Colors.red.shade700 : Colors.green.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // ✅ TODAY TOP 3 CARDS
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: _StatCard(
                                icon: Icons.newspaper,
                                label: 'Current Papers',
                                value: currentPapersToday.toString(),
                                color: Colors.blue,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _StatCard(
                                icon: Icons.shopping_cart,
                                label: 'Total Bought',
                                value: totalBoughtToday.toString(),
                                color: Colors.orange,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _StatCard(
                                icon: Icons.undo,
                                label: 'Returned',
                                value: totalReturnedToday.toString(),
                                color: Colors.purple,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 16),

                      // ✅ TODAY PAYMENT SUMMARY
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Card(
                          elevation: 2,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Today Payment Summary',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                _InfoRow(
                                  label: 'Today Cost',
                                  value: 'Rs ${todayCost.toStringAsFixed(2)}',
                                  color: Colors.blue,
                                ),
                                const SizedBox(height: 8),
                                _InfoRow(
                                  label: 'Today Payment Received',
                                  value:
                                  'Rs ${todayPaymentReceived.toStringAsFixed(2)}',
                                  color: Colors.green,
                                ),
                                const SizedBox(height: 8),
                                Builder(
                                  builder: (context) {
                                    final todayRemaining = todayCost - todayPaymentReceived;
                                    final isRemainingOwed = todayRemaining > 0;
                                    return _InfoRow(
                                      label: isRemainingOwed
                                          ? 'Today Remaining Payment'
                                          : 'Today Advance Paid',
                                      value: 'Rs ${todayRemaining.abs().toStringAsFixed(2)}',
                                      color: isRemainingOwed ? Colors.red : Colors.green,
                                    );
                                  },
                                ),
                                const Divider(height: 24),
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
                                  padding:
                                  const EdgeInsets.symmetric(vertical: 16),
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
                                  padding:
                                  const EdgeInsets.symmetric(vertical: 16),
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
                                  padding:
                                  const EdgeInsets.symmetric(vertical: 16),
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
                              IconButton(
                                tooltip: 'Share Monthly Table',
                                icon: const Icon(Icons.share),
                                onPressed: () => _shareMonthlyHistory(
                                  customer: customer,
                                  globalPrice: globalPrice,
                                ),
                              ),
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
                            final tx = customer.transactions[
                            customer.transactions.length - 1 - index];
                            return _TransactionTile(
                              transaction: tx,
                              onEdit: () => _editTransaction(
                                customer: customer,
                                transaction: tx,
                              ),
                            );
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

// =======================
// UI Helpers
// =======================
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
        Text(label, style: TextStyle(color: Colors.grey.shade700)),
        Text(
          value,
          style: TextStyle(fontWeight: FontWeight.bold, color: color),
        ),
      ],
    );
  }
}

class _TransactionTile extends StatelessWidget {
  final Transaction transaction;
  final VoidCallback onEdit;

  const _TransactionTile({
    required this.transaction,
    required this.onEdit,
  });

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
        trailing: IconButton(
          tooltip: 'Edit',
          icon: const Icon(Icons.edit),
          onPressed: onEdit,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(subtitle),
            Text(
              '${transaction.date.day}/${transaction.date.month}/${transaction.date.year} '
                  '${transaction.date.hour}:${transaction.date.minute.toString().padLeft(2, '0')}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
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

// =======================
// Edit Transaction Dialog
// =======================
class _EditTransactionDialog extends StatefulWidget {
  final Transaction transaction;

  const _EditTransactionDialog({required this.transaction});

  @override
  State<_EditTransactionDialog> createState() => _EditTransactionDialogState();
}

class _EditTransactionDialogState extends State<_EditTransactionDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _quantityController;
  late final TextEditingController _amountController;
  late final TextEditingController _notesController;

  @override
  void initState() {
    super.initState();
    _quantityController =
        TextEditingController(text: widget.transaction.quantity.toString());
    _amountController =
        TextEditingController(text: widget.transaction.amount.toStringAsFixed(2));
    _notesController = TextEditingController(text: widget.transaction.notes ?? '');
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.transaction;
    final isPayment = t.type == TransactionType.payment;
    final isPurchaseOrReturn =
        t.type == TransactionType.purchase || t.type == TransactionType.return_;
    final isAdjust = t.type == TransactionType.openingBalance;

    final title = switch (t.type) {
      TransactionType.purchase => 'Edit Purchase',
      TransactionType.return_ => 'Edit Return',
      TransactionType.payment => 'Edit Payment',
      TransactionType.openingBalance => 'Edit Pending/Adjust',
    };

    return AlertDialog(
      title: Text(title),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isPurchaseOrReturn)
              TextFormField(
                controller: _quantityController,
                decoration: const InputDecoration(
                  labelText: 'Quantity',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.number,
                validator: (v) {
                  final q = int.tryParse((v ?? '').trim());
                  if (q == null) return 'Enter valid quantity';
                  if (t.type == TransactionType.purchase && q <= 0) {
                    return 'Quantity must be > 0';
                  }
                  if (t.type == TransactionType.return_ && q < 0) {
                    return 'Quantity must be >= 0';
                  }
                  return null;
                },
              ),
            if (isPayment || isAdjust) ...[
              TextFormField(
                controller: _amountController,
                decoration: InputDecoration(
                  labelText:
                  isAdjust ? 'Adjustment Amount (Rs)' : 'Payment Amount (Rs)',
                  border: const OutlineInputBorder(),
                  helperText: isAdjust
                      ? 'Positive adds pending, Negative reduces pending'
                      : null,
                  helperMaxLines: 2,
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                validator: (v) {
                  final a = double.tryParse((v ?? '').trim());
                  if (a == null) return 'Enter valid amount';
                  if (isPayment && a <= 0) return 'Amount must be > 0';
                  return null;
                },
              ),
            ],
            const SizedBox(height: 10),
            TextFormField(
              controller: _notesController,
              decoration: const InputDecoration(
                labelText: 'Notes (Optional)',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;

            final result = <String, dynamic>{
              'notes': _notesController.text.trim().isEmpty
                  ? null
                  : _notesController.text.trim(),
            };

            if (isPurchaseOrReturn) {
              result['quantity'] =
                  int.tryParse(_quantityController.text.trim()) ?? 0;
            } else {
              result['amount'] =
                  double.tryParse(_amountController.text.trim()) ?? 0.0;
            }

            Navigator.pop(context, result);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}