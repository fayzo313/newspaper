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
import '../services/settin_service.dart';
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
  final PinService _pinService = PinService();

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
  // DAILY ORDER & TOMORROW
  // =======================
  int _getYesterdayPurchase(Customer customer) {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    return customer.transactions
        .where((t) =>
            t.type == TransactionType.purchase &&
            t.date.year == yesterday.year &&
            t.date.month == yesterday.month &&
            t.date.day == yesterday.day)
        .fold(0, (acc, t) => acc + t.quantity);
  }

  Future<void> _editDailyOrder(Customer customer) async {
    final ctrl = TextEditingController(
        text: customer.dailyOrder > 0 ? '${customer.dailyOrder}' : '');
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Set Daily Order',
            style: TextStyle(fontWeight: FontWeight.w700)),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Papers per day',
            hintText: 'e.g. 10',
            filled: true,
            fillColor: const Color(0xFFF1F5F9),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              final v = int.tryParse(ctrl.text.trim());
              if (v != null && v >= 0) Navigator.pop(ctx, v);
            },
            child: const Text('Save',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null && mounted) {
      await _customerService.updateDailyOrder(customer.id, result);
    }
  }

  Future<void> _scheduleTomorrow(Customer customer) async {
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => _ScheduleTomorrowDialog(
        initialValue: customer.tomorrowOrder,
      ),
    );
    if (result != null && mounted) {
      // Capture messenger BEFORE any await
      final messenger = ScaffoldMessenger.of(context);
      await _customerService.updateTomorrowOrder(customer.id, result);
      messenger.showSnackBar(
        SnackBar(
          content: Text(result == 0
              ? 'Tomorrow schedule cleared'
              : '$result papers scheduled for tomorrow'),
          backgroundColor:
              result == 0 ? const Color(0xFF64748B) : const Color(0xFF0D9488),
        ),
      );
    }
  }

  Future<void> _quickBillToday(Customer customer, double globalPrice) async {
    // Use tomorrowOrder if set (it was yesterday's schedule), else dailyOrder
    final qty =
        customer.tomorrowOrder > 0 ? customer.tomorrowOrder : customer.dailyOrder;
    if (qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Set a daily order or schedule papers first'),
          backgroundColor: Color(0xFFF59E0B),
        ),
      );
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Confirm Today\'s Bill',
            style: TextStyle(fontWeight: FontWeight.w700)),
        content: RichText(
          text: TextSpan(
            style: const TextStyle(fontSize: 15, color: Color(0xFF334155)),
            children: [
              const TextSpan(text: 'Add '),
              TextSpan(
                  text: '$qty papers',
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, color: Color(0xFF1E3A8A))),
              const TextSpan(text: ' purchase for today?'),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm',
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: Color(0xFF16A34A))),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    // Capture messenger BEFORE any await to avoid async gap context access
    final messenger = ScaffoldMessenger.of(context);
    final wasTomorrowOrder = customer.tomorrowOrder > 0;
    final tx = Transaction(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      type: TransactionType.purchase,
      quantity: qty,
      amount: qty * globalPrice,
      date: DateTime.now(),
      notes: wasTomorrowOrder ? 'Pre-scheduled order' : 'Quick bill (daily order)',
    );
    await _addTransaction(tx);
    if (wasTomorrowOrder) {
      await _customerService.updateTomorrowOrder(customer.id, 0);
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text('$qty papers billed for today'),
        backgroundColor: const Color(0xFF16A34A),
      ),
    );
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
    DateTime? forDate, // if null, uses today
  }) {
    final now = forDate ?? DateTime.now();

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

    final dateLabel = '${now.day}/${now.month}/${now.year}';
    final isToday = _isSameDay(now, DateTime.now());
    final dayLabel = isToday ? 'Today' : dateLabel;

    final buffer = StringBuffer();
    buffer.writeln('*Salam News Agency*');
    buffer.writeln('$dayLabel Bill');
    buffer.writeln('---------------------');
    buffer.writeln('Name: ${customer.name}');
    buffer.writeln('Phone: ${customer.phoneNumber}');
    buffer.writeln('');
    buffer.writeln('$dayLabel Papers: $todayNetPapers');
    buffer.writeln('Bought: $todayBought');
    buffer.writeln('Returned: $todayReturned');
    buffer.writeln('Price per Paper: Rs ${globalPrice.toStringAsFixed(2)}');
    buffer.writeln('Cost: Rs ${todayCost.toStringAsFixed(2)}');
    buffer.writeln(
      'Payment Received: Rs ${todayPreviousPayments.toStringAsFixed(2)}',
    );
    buffer.writeln(
      isTodayOwed
          ? 'Remaining To Pay: Rs ${todayBalance.abs().toStringAsFixed(2)}'
          : 'Extra/Paid Balance: Rs ${todayBalance.abs().toStringAsFixed(2)}',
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
    buffer.writeln('Date: $dateLabel');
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
              backgroundColor: const Color(0xFFF1F5F9),
              appBar: AppBar(
                flexibleSpace: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF1E3A8A), Color(0xFF2563EB)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                ),
                backgroundColor: Colors.transparent,
                foregroundColor: Colors.white,
                elevation: 0,
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      customer.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 17,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      customer.phoneNumber,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.75),
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
                actions: [
                  _AppBarBtn(icon: Icons.print_rounded, tooltip: 'Print Bill',
                    onPressed: () => _printBill(customer: customer, balance: balance, globalPrice: globalPrice),
                  ),
                  _AppBarBtn(
                    icon: Icons.share_rounded,
                    tooltip: 'Share Bill',
                    onPressed: () async {
                      // Step 1: Pick date
                      final now = DateTime.now();
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: now,
                        firstDate: DateTime(2020),
                        lastDate: now,
                        helpText: 'Select bill date',
                      );
                      if (picked == null || !mounted) return;

                      final text = _buildShareText(
                        customer: customer,
                        balance: balance,
                        globalPrice: globalPrice,
                        forDate: picked,
                      );

                      // Step 2: Choose channel
                      if (!mounted) return;
                      final choice = await showDialog<String>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                          title: const Text('Share Bill',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          content: Text(
                            'Send bill for ${picked.day}/${picked.month}/${picked.year} '
                            'to ${customer.phoneNumber}?',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, 'cancel'),
                              child: const Text('Cancel'),
                            ),
                            TextButton.icon(
                              onPressed: () => Navigator.pop(ctx, 'sms'),
                              icon: const Icon(Icons.sms),
                              label: const Text('SMS'),
                            ),
                            TextButton.icon(
                              onPressed: () => Navigator.pop(ctx, 'whatsapp'),
                              icon: const Icon(Icons.chat),
                              label: const Text('WhatsApp'),
                            ),
                          ],
                        ),
                      );

                      if (choice == 'sms') {
                        await _shareAsSms(phoneNumber: customer.phoneNumber, message: text);
                      } else if (choice == 'whatsapp') {
                        await _shareOnWhatsApp(phoneNumber: customer.phoneNumber, message: text);
                      }
                    },
                  ),
                  _AppBarBtn(icon: Icons.edit_rounded, tooltip: 'Edit Customer',
                    onPressed: () async {
                      final granted = await showDialog<bool>(
                        context: context,
                        builder: (_) => _EditPasswordDialog(pinService: _pinService),
                      );
                      if (granted == true && mounted) {
                        await _updateCustomerDetails(
                            customer: customer, currentBalance: balance);
                      }
                    },
                  ),
                  _AppBarBtn(
                    icon: Icons.delete_rounded,
                    tooltip: 'Delete Customer',
                    onPressed: () async {
                      final confirm = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          title: const Text('Delete Customer',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                          content: Text(
                            'Are you sure you want to delete ${customer.name}? This cannot be undone.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: const Text('Cancel'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(context, true),
                              style: TextButton.styleFrom(foregroundColor: Colors.red),
                              child: const Text('Delete'),
                            ),
                          ],
                        ),
                      );

                      if (confirm == true && mounted) {
                        final nav = Navigator.of(context);
                        await _customerService.deleteCustomer(customer.id);
                        nav.pop();
                      }
                    },
                  ),
                ],
              ),
              body: RefreshIndicator(
                color: const Color(0xFF2563EB),
                onRefresh: () async => setState(() {}),
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ── Balance hero card ──────────────────────────────
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: isOwed
                                ? [const Color(0xFFDC2626), const Color(0xFFEF4444)]
                                : [const Color(0xFF16A34A), const Color(0xFF22C55E)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: (isOwed ? const Color(0xFFDC2626) : const Color(0xFF16A34A))
                                  .withValues(alpha: 0.3),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(
                                isOwed ? Icons.trending_up_rounded : Icons.done_all_rounded,
                                color: Colors.white,
                                size: 28,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isOwed ? 'Amount Due' : 'Advance / Paid',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white.withValues(alpha: 0.85),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Rs ${balance.abs().toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 16),

                      // ── Today stat chips ───────────────────────────────
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Expanded(child: _StatCard(icon: Icons.newspaper_rounded,   label: 'Today Papers', value: currentPapersToday.toString(), color: const Color(0xFF2563EB))),
                            const SizedBox(width: 10),
                            Expanded(child: _StatCard(icon: Icons.add_shopping_cart_rounded, label: 'Bought',        value: totalBoughtToday.toString(),   color: const Color(0xFFF59E0B))),
                            const SizedBox(width: 10),
                            Expanded(child: _StatCard(icon: Icons.undo_rounded,        label: 'Returned',     value: totalReturnedToday.toString(), color: const Color(0xFF7C3AED))),
                          ],
                        ),
                      ),

                      const SizedBox(height: 14),

                      // ── Today payment summary ──────────────────────────
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.05),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(7),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEFF6FF),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Icon(Icons.today_rounded,
                                          color: Color(0xFF2563EB), size: 18),
                                    ),
                                    const SizedBox(width: 10),
                                    const Text(
                                      'Today Payment Summary',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                _InfoRow(label: 'Today Cost',             value: 'Rs ${todayCost.toStringAsFixed(2)}',            color: const Color(0xFF2563EB)),
                                const SizedBox(height: 10),
                                _InfoRow(label: 'Today Payment Received', value: 'Rs ${todayPaymentReceived.toStringAsFixed(2)}', color: const Color(0xFF16A34A)),
                                const SizedBox(height: 10),
                                Builder(builder: (context) {
                                  final todayRemaining = todayCost - todayPaymentReceived;
                                  final isRemainingOwed = todayRemaining > 0;
                                  return _InfoRow(
                                    label: isRemainingOwed ? 'Today Remaining' : 'Today Advance Paid',
                                    value: 'Rs ${todayRemaining.abs().toStringAsFixed(2)}',
                                    color: isRemainingOwed ? const Color(0xFFDC2626) : const Color(0xFF16A34A),
                                  );
                                }),
                                Divider(height: 24, color: Colors.grey.shade200),
                                _InfoRow(label: 'Price per Paper', value: 'Rs ${globalPrice.toStringAsFixed(2)}', color: const Color(0xFF64748B)),
                              ],
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 14),

                      // ── Daily Order & Tomorrow card ────────────────────
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.06),
                                blurRadius: 12,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // ── Header ──
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEFF6FF),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Icon(Icons.event_note_rounded,
                                          color: Color(0xFF1E3A8A), size: 20),
                                    ),
                                    const SizedBox(width: 10),
                                    const Expanded(
                                      child: Text('Paper Schedule',
                                          style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF0F172A))),
                                    ),
                                    // Edit daily order
                                    InkWell(
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: () => _editDailyOrder(customer),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF1F5F9),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.edit_rounded,
                                                size: 13,
                                                color: Color(0xFF64748B)),
                                            SizedBox(width: 4),
                                            Text('Daily',
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF64748B))),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),

                                const SizedBox(height: 14),

                                // ── 3 stat boxes ──
                                Row(
                                  children: [
                                    // Daily order
                                    Expanded(
                                      child: _ScheduleBox(
                                        label: 'Daily Order',
                                        value: customer.dailyOrder > 0
                                            ? '${customer.dailyOrder}'
                                            : '—',
                                        unit: customer.dailyOrder > 0
                                            ? 'papers/day'
                                            : 'not set',
                                        color: const Color(0xFF1E3A8A),
                                        bg: const Color(0xFFEFF6FF),
                                        active: customer.dailyOrder > 0,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    // Yesterday
                                    Expanded(
                                      child: _ScheduleBox(
                                        label: 'Yesterday',
                                        value: () {
                                          final y = _getYesterdayPurchase(customer);
                                          return y > 0 ? '$y' : '—';
                                        }(),
                                        unit: () {
                                          final y = _getYesterdayPurchase(customer);
                                          return y > 0 ? 'papers taken' : 'no purchase';
                                        }(),
                                        color: const Color(0xFF64748B),
                                        bg: const Color(0xFFF8FAFC),
                                        active: _getYesterdayPurchase(customer) > 0,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    // Tomorrow scheduled
                                    Expanded(
                                      child: _ScheduleBox(
                                        label: 'Tomorrow',
                                        value: customer.tomorrowOrder > 0
                                            ? '${customer.tomorrowOrder}'
                                            : '—',
                                        unit: customer.tomorrowOrder > 0
                                            ? 'scheduled'
                                            : 'not set',
                                        color: const Color(0xFF0D9488),
                                        bg: const Color(0xFFF0FDFA),
                                        active: customer.tomorrowOrder > 0,
                                      ),
                                    ),
                                  ],
                                ),

                                const SizedBox(height: 12),

                                // ── Tomorrow scheduled banner ──
                                if (customer.tomorrowOrder > 0)
                                  Container(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF0FDFA),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                          color: const Color(0xFF0D9488)
                                              .withValues(alpha: 0.4)),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(Icons.schedule_rounded,
                                            size: 16, color: Color(0xFF0D9488)),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            '${customer.tomorrowOrder} papers pre-scheduled for tomorrow',
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF0D9488),
                                            ),
                                          ),
                                        ),
                                        InkWell(
                                          onTap: () => _customerService
                                              .updateTomorrowOrder(
                                                  customer.id, 0),
                                          child: const Icon(Icons.close_rounded,
                                              size: 16,
                                              color: Color(0xFF0D9488)),
                                        ),
                                      ],
                                    ),
                                  ),

                                // ── Action row ──
                                Row(
                                  children: [
                                    // Schedule for tomorrow button
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: () =>
                                            _scheduleTomorrow(customer),
                                        icon: const Icon(
                                            Icons.calendar_today_rounded,
                                            size: 16),
                                        label: const Text('Tomorrow',
                                            style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600)),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              const Color(0xFF0D9488),
                                          side: const BorderSide(
                                              color: Color(0xFF0D9488)),
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 12),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    // Quick bill today button
                                    Expanded(
                                      flex: 2,
                                      child: ElevatedButton.icon(
                                        onPressed: (customer.tomorrowOrder > 0 ||
                                                customer.dailyOrder > 0)
                                            ? () => _quickBillToday(
                                                customer, globalPrice)
                                            : null,
                                        icon: const Icon(Icons.bolt_rounded,
                                            size: 18),
                                        label: Text(
                                          customer.tomorrowOrder > 0
                                              ? 'Bill Today (${customer.tomorrowOrder} papers)'
                                              : customer.dailyOrder > 0
                                                  ? 'Quick Bill (${customer.dailyOrder} papers)'
                                                  : 'Set order to quick bill',
                                          style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              customer.tomorrowOrder > 0 ||
                                                      customer.dailyOrder > 0
                                                  ? const Color(0xFF0D9488)
                                                  : Colors.grey.shade300,
                                          foregroundColor: Colors.white,
                                          disabledForegroundColor:
                                              Colors.grey.shade500,
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 12),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          elevation: 0,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 14),

                      // ── Action buttons ─────────────────────────────────
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          children: [
                            _ActionButton(
                              label: 'Purchase Paper',
                              icon: Icons.add_shopping_cart_rounded,
                              color: const Color(0xFFF59E0B),
                              onPressed: () => _showAddTransactionDialog(TransactionType.purchase),
                            ),
                            const SizedBox(height: 10),
                            _ActionButton(
                              label: 'Return Papers',
                              icon: Icons.undo_rounded,
                              color: const Color(0xFF7C3AED),
                              onPressed: () => _showAddTransactionDialog(TransactionType.return_),
                            ),
                            const SizedBox(height: 10),
                            _ActionButton(
                              label: 'Receive Payment',
                              icon: Icons.payments_rounded,
                              color: const Color(0xFF16A34A),
                              onPressed: () => _showAddTransactionDialog(TransactionType.payment),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 20),

                      // ── Transaction history ────────────────────────────
                      if (customer.transactions.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            children: [
                              const Text(
                                'Transaction History',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const Spacer(),
                              Material(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(8),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () => _shareMonthlyHistory(
                                    customer: customer, globalPrice: globalPrice),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.share_rounded, size: 14, color: Color(0xFF2563EB)),
                                        SizedBox(width: 5),
                                        Text('Share Monthly', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF2563EB))),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${customer.transactions.length}',
                                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          itemCount: customer.transactions.length,
                          itemBuilder: (context, index) {
                            final tx = customer.transactions[customer.transactions.length - 1 - index];
                            return _TransactionTile(
                              transaction: tx,
                              onEdit: () => _editTransaction(customer: customer, transaction: tx),
                            );
                          },
                        ),
                      ] else
                        const SizedBox(height: 24),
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

// ── Edit password gate dialog ──────────────────────────────────────────────
class _EditPasswordDialog extends StatefulWidget {
  final PinService pinService;
  const _EditPasswordDialog({required this.pinService});

  @override
  State<_EditPasswordDialog> createState() => _EditPasswordDialogState();
}

class _EditPasswordDialogState extends State<_EditPasswordDialog> {
  final _ctrl = TextEditingController();
  bool _checking = false;
  bool _wrong = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final entered = _ctrl.text.trim();
    if (entered.isEmpty) return;
    setState(() { _checking = true; _wrong = false; });
    final ok = await widget.pinService.verifyEditPassword(entered);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() { _checking = false; _wrong = true; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Row(
        children: [
          Icon(Icons.lock_outline_rounded, color: Color(0xFF1E3A8A), size: 22),
          SizedBox(width: 8),
          Text('Enter Edit Password',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _ctrl,
            autofocus: true,
            obscureText: true,
            onSubmitted: (_) => _verify(),
            decoration: InputDecoration(
              labelText: 'Password',
              errorText: _wrong ? 'Wrong password' : null,
              filled: true,
              fillColor: _wrong
                  ? const Color(0xFFFEF2F2)
                  : const Color(0xFFF1F5F9),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: _wrong
                      ? const Color(0xFFDC2626).withValues(alpha: 0.5)
                      : Colors.transparent,
                ),
              ),
            ),
            onChanged: (_) { if (_wrong) setState(() => _wrong = false); },
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _checking ? null : _verify,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF1E3A8A),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10)),
          ),
          child: _checking
              ? const SizedBox(
                  width: 18, height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(Colors.white)))
              : const Text('Unlock', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

class _ScheduleTomorrowDialog extends StatefulWidget {
  final int initialValue;
  const _ScheduleTomorrowDialog({required this.initialValue});

  @override
  State<_ScheduleTomorrowDialog> createState() =>
      _ScheduleTomorrowDialogState();
}

class _ScheduleTomorrowDialogState extends State<_ScheduleTomorrowDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
        text: widget.initialValue > 0 ? '${widget.initialValue}' : '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('Schedule for Tomorrow',
          style: TextStyle(fontWeight: FontWeight.w700)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'How many papers for tomorrow?',
              style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ctrl,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Quantity',
                hintText: 'e.g. 10',
                filled: true,
                fillColor: const Color(0xFFF1F5F9),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none),
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.initialValue > 0)
          TextButton(
            onPressed: () => Navigator.pop(context, 0),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Clear'),
          ),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        TextButton(
          onPressed: () {
            final v = int.tryParse(_ctrl.text.trim());
            if (v != null && v > 0) Navigator.pop(context, v);
          },
          child: const Text('Schedule',
              style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

class _ScheduleBox extends StatelessWidget {
  final String label;
  final String value;
  final String unit;
  final Color color;
  final Color bg;
  final bool active;

  const _ScheduleBox({
    required this.label,
    required this.value,
    required this.unit,
    required this.color,
    required this.bg,
    required this.active,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: active ? bg : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: active ? color.withValues(alpha: 0.3) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: Colors.grey.shade500)),
          const SizedBox(height: 4),
          Text(value,
              style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: active ? color : Colors.grey.shade400)),
          Text(unit,
              style: TextStyle(
                  fontSize: 10,
                  color: active ? color.withValues(alpha: 0.7) : Colors.grey.shade400)),
        ],
      ),
    );
  }
}

class _AppBarBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  const _AppBarBtn({required this.icon, required this.tooltip, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onPressed,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: Colors.white, size: 20),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onPressed;
  const _ActionButton({required this.label, required this.icon, required this.color, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _StatCard({required this.icon, required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 2)),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(height: 8),
          Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color)),
          const SizedBox(height: 3),
          Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)), textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _InfoRow({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFF64748B), fontWeight: FontWeight.w500)),
        Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
      ],
    );
  }
}

class _TransactionTile extends StatelessWidget {
  final Transaction transaction;
  final VoidCallback onEdit;

  const _TransactionTile({required this.transaction, required this.onEdit});

  @override
  Widget build(BuildContext context) {
    late IconData icon;
    late Color color;
    late String title;
    late String tag;

    switch (transaction.type) {
      case TransactionType.purchase:
        icon = Icons.add_shopping_cart_rounded;
        color = const Color(0xFFF59E0B);
        title = 'Purchased ${transaction.quantity} papers';
        tag = 'Purchase';
        break;
      case TransactionType.return_:
        icon = Icons.undo_rounded;
        color = const Color(0xFF7C3AED);
        title = 'Returned ${transaction.quantity} papers';
        tag = 'Return';
        break;
      case TransactionType.payment:
        icon = Icons.payments_rounded;
        color = const Color(0xFF16A34A);
        title = 'Payment: Rs ${transaction.amount.toStringAsFixed(2)}';
        tag = 'Payment';
        break;
      case TransactionType.openingBalance:
        icon = Icons.account_balance_wallet_rounded;
        color = transaction.amount >= 0 ? const Color(0xFF0D9488) : const Color(0xFFDC2626);
        title = transaction.amount >= 0
            ? 'Pending Balance (Paid): Rs ${transaction.amount.toStringAsFixed(2)}'
            : 'Pending Balance (To Pay): Rs ${transaction.amount.abs().toStringAsFixed(2)}';
        tag = 'Adjustment';
        break;
    }

    final dateStr =
        '${transaction.date.day}/${transaction.date.month}/${transaction.date.year}  '
        '${transaction.date.hour}:${transaction.date.minute.toString().padLeft(2, '0')}';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 2)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: IntrinsicHeight(
          child: Row(
            children: [
              Container(width: 4, color: color),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(icon, color: color, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF0F172A)),
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(tag, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color)),
                                ),
                                const SizedBox(width: 8),
                                Text(dateStr, style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
                              ],
                            ),
                            if (transaction.notes != null && transaction.notes!.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(transaction.notes!,
                                style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8), fontStyle: FontStyle.italic),
                              ),
                            ],
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.edit_rounded, size: 18),
                        color: const Color(0xFF94A3B8),
                        tooltip: 'Edit',
                        onPressed: onEdit,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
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
                  if (q < 0) return 'Quantity cannot be negative';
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