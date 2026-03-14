import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/customer.dart';
import '../services/customer_service.dart';
import '../services/settings_service.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final CustomerService _customerService = CustomerService();
  final SettingsService _settingsService = SettingsService();
  List<Customer> _allCustomers = [];
  List<Customer> _filteredCustomers = [];
  Map<String, double> _cumulativeBalances = {};
  DateTime? _startDate;
  DateTime? _endDate;
  bool _isLoading = true;
  double _globalPrice = 18.0;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final customers = await _customerService.getCustomers();
    final price = await _settingsService.getNewspaperPrice();
    setState(() {
      _allCustomers = customers;
      _filteredCustomers = customers;
      _globalPrice = price;
      _isLoading = false;
    });
  }

  bool _isTransactionInRange(Transaction transaction) {
    final transactionDate = DateTime(
      transaction.date.year,
      transaction.date.month,
      transaction.date.day,
    );

    if (_startDate != null && _endDate != null) {
      final start = DateTime(
        _startDate!.year,
        _startDate!.month,
        _startDate!.day,
      );
      final end = DateTime(_endDate!.year, _endDate!.month, _endDate!.day);
      return transactionDate.isAfter(start.subtract(const Duration(days: 1))) &&
          transactionDate.isBefore(end.add(const Duration(days: 1)));
    } else if (_startDate != null) {
      final start = DateTime(
        _startDate!.year,
        _startDate!.month,
        _startDate!.day,
      );
      return transactionDate.isAfter(start.subtract(const Duration(days: 1)));
    } else if (_endDate != null) {
      final end = DateTime(_endDate!.year, _endDate!.month, _endDate!.day);
      return transactionDate.isBefore(end.add(const Duration(days: 1)));
    }
    return false;
  }

  // Get balance for a customer - uses cumulative balance when date filter is active
  double _getBalance(Customer customer) {
    if (_cumulativeBalances.containsKey(customer.id)) {
      return _cumulativeBalances[customer.id]!;
    }
    return customer.getCurrentBalance(_globalPrice);
  }

  void _applyDateFilter() {
    if (_startDate == null && _endDate == null) {
      setState(() {
        _filteredCustomers = _allCustomers;
        _cumulativeBalances = {};
      });
      return;
    }

    final endDate = _endDate ?? DateTime.now();
    final end = DateTime(endDate.year, endDate.month, endDate.day);

    setState(() {
      _cumulativeBalances = {};
      _filteredCustomers = _allCustomers
          .map((customer) {
            // Filter transactions within the selected date range (for bought/returned/received columns)
            final filteredTransactions = customer.transactions
                .where((t) => _isTransactionInRange(t))
                .toList();
            if (filteredTransactions.isEmpty) return null;

            // Calculate cumulative balance using ALL transactions up to end date
            // This ensures "Pending money" shows the correct historical balance
            final cumulativeTransactions = customer.transactions.where((t) {
              final td = DateTime(t.date.year, t.date.month, t.date.day);
              return td.isBefore(end.add(const Duration(days: 1)));
            }).toList();
            final tempCustomer = customer.copyWith(
              transactions: cumulativeTransactions,
            );
            _cumulativeBalances[customer.id] = tempCustomer.getCurrentBalance(
              _globalPrice,
            );

            return customer.copyWith(transactions: filteredTransactions);
          })
          .whereType<Customer>()
          .toList();
    });
  }

  Future<void> _selectStartDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() {
        _startDate = picked;
      });
      _applyDateFilter();
    }
  }

  Future<void> _selectEndDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _endDate ?? DateTime.now(),
      firstDate: _startDate ?? DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() {
        _endDate = picked;
      });
      _applyDateFilter();
    }
  }

  void _clearFilters() {
    setState(() {
      _startDate = null;
      _endDate = null;
      _filteredCustomers = _allCustomers;
      _cumulativeBalances = {};
    });
  }

  Future<void> _shareReceipt() async {
    final receipt = _generateReceiptText();
    await Share.share(receipt, subject: 'Salam News Agency Receipt');
  }

  Future<void> _printReceipt() async {
    final pdf = await _generatePdf();
    await Printing.layoutPdf(onLayout: (PdfPageFormat format) async => pdf);
  }

  String _generateReceiptText() {
    final buffer = StringBuffer();
    buffer.writeln('═══════════════════════════════════');
    buffer.writeln('      SALAM NEWS AGENCY RECEIPT');
    buffer.writeln('═══════════════════════════════════');
    buffer.writeln('');
    buffer.writeln('Date: ${DateFormat('dd/MM/yyyy').format(DateTime.now())}');
    buffer.writeln('Price per Paper: Rs ${_globalPrice.toStringAsFixed(2)}');
    buffer.writeln('');

    if (_startDate != null || _endDate != null) {
      buffer.writeln('Filter Period:');
      if (_startDate != null) {
        buffer.writeln(
          '  From: ${DateFormat('dd/MM/yyyy').format(_startDate!)}',
        );
      }
      if (_endDate != null) {
        buffer.writeln('  To: ${DateFormat('dd/MM/yyyy').format(_endDate!)}');
      }
      buffer.writeln('');
    }

    buffer.writeln('═══════════════════════════════════');
    buffer.writeln('CUSTOMER DETAILS');
    buffer.writeln('═══════════════════════════════════');
    buffer.writeln('');

    double totalOwed = 0;
    double totalPaid = 0;

    for (final customer in _filteredCustomers) {
      final balance = _getBalance(customer);
      final isOwed = balance > 0;

      buffer.writeln('───────────────────────────────────');
      buffer.writeln('Customer: ${customer.name}');
      buffer.writeln('Phone: ${customer.phoneNumber}');
      buffer.writeln(
        'Current Papers: ${customer.totalNewspapersBought - customer.totalNewspapersReturned}',
      );
      buffer.writeln('Total Bought: ${customer.totalNewspapersBought}');
      buffer.writeln('Total Returned: ${customer.totalNewspapersReturned}');
      buffer.writeln(
        'Total Payment: Rs ${customer.totalPaymentReceived.toStringAsFixed(2)}',
      );
      buffer.writeln(
        'Balance: ${isOwed ? "To Pay" : "Pending"} Rs ${balance.abs().toStringAsFixed(2)}',
      );
      buffer.writeln('');

      if (isOwed) {
        totalOwed += balance;
      } else {
        totalPaid += balance.abs();
      }
    }

    buffer.writeln('═══════════════════════════════════');
    buffer.writeln('SUMMARY');
    buffer.writeln('═══════════════════════════════════');
    buffer.writeln('Total Customers: ${_filteredCustomers.length}');
    buffer.writeln('Total Amount Due: Rs ${totalOwed.toStringAsFixed(2)}');
    buffer.writeln('Total Pending: Rs ${totalPaid.toStringAsFixed(2)}');
    buffer.writeln('');
    buffer.writeln('═══════════════════════════════════');
    buffer.writeln(
      'Generated on: ${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())}',
    );
    buffer.writeln('═══════════════════════════════════');

    return buffer.toString();
  }

  Future<Uint8List> _generatePdf() async {
    final pdf = pw.Document();
    final dateFormat = DateFormat('dd/MM/yyyy');

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        build: (pw.Context context) {
          // Calculate totals for table (same logic as on-screen table)
          int totalNewspapers = 0;
          int totalReturns = 0;
          double totalReceived = 0;
          double totalPending = 0;

          for (final customer in _filteredCustomers) {
            totalNewspapers += customer.totalNewspapersBought;
            totalReturns += customer.totalNewspapersReturned;
            totalReceived += customer.totalPaymentReceived;
            final balance = _getBalance(customer);
            if (balance > 0) {
              totalPending += balance; // Owed
            } else {
              totalPending += balance.abs(); // Pending (already paid)
            }
          }

          return [
            pw.Header(
              level: 0,
              child: pw.Column(
                children: [
                  pw.Text(
                    'NEWSPAPER BILLING RECEIPT',
                    style: pw.TextStyle(
                      fontSize: 24,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 10),
                  pw.Text(
                    'Date: ${dateFormat.format(DateTime.now())}',
                    style: const pw.TextStyle(fontSize: 12),
                  ),
                  pw.Text(
                    'Price per Paper: Rs ${_globalPrice.toStringAsFixed(2)}',
                    style: const pw.TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
            if (_startDate != null || _endDate != null) ...[
              pw.SizedBox(height: 10),
              pw.Text(
                'Filter Period: ${_startDate != null ? dateFormat.format(_startDate!) : "All"} - ${_endDate != null ? dateFormat.format(_endDate!) : "All"}',
                style: const pw.TextStyle(fontSize: 10),
              ),
            ],
            pw.SizedBox(height: 20),
            // Table matching on-screen layout
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.blue700, width: 1.5),
              columnWidths: {
                0: const pw.FixedColumnWidth(40), // S.No.
                1: const pw.FixedColumnWidth(120), // Name
                2: const pw.FixedColumnWidth(60), // No. New
                3: const pw.FixedColumnWidth(60), // No. /
                4: const pw.FixedColumnWidth(90), // Received money
                5: const pw.FixedColumnWidth(90), // Pending money
              },
              children: [
                // Header row
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.blue700),
                  children: [
                    _pdfCell('S.No.', isHeader: true),
                    _pdfCell('Name', isHeader: true),
                    _pdfCell('No.\nNew', isHeader: true, isCentered: true),
                    _pdfCell('No.\n/', isHeader: true, isCentered: true),
                    _pdfCell(
                      'Received\nmoney',
                      isHeader: true,
                      isCentered: true,
                    ),
                    _pdfCell(
                      'Pending\nmoney',
                      isHeader: true,
                      isCentered: true,
                    ),
                  ],
                ),
                // Data rows
                ...List.generate(_filteredCustomers.length, (index) {
                  final customer = _filteredCustomers[index];
                  final balance = _getBalance(customer);
                  final isOwed = balance > 0;
                  final pendingAmount = balance.abs();

                  return pw.TableRow(
                    decoration: pw.BoxDecoration(
                      color: index % 2 == 0
                          ? PdfColors.white
                          : PdfColors.grey100,
                    ),
                    children: [
                      _pdfCell('${index + 1}', isCentered: true),
                      _pdfCell(customer.name),
                      _pdfCell(
                        '${customer.totalNewspapersBought}',
                        isCentered: true,
                      ),
                      _pdfCell(
                        '${customer.totalNewspapersReturned}',
                        isCentered: true,
                      ),
                      _pdfCell(
                        'Rs ${customer.totalPaymentReceived.toStringAsFixed(0)}',
                        isCentered: true,
                      ),
                      _pdfCell(
                        'Rs ${pendingAmount.toStringAsFixed(0)}',
                        isCentered: true,
                        textColor: isOwed
                            ? PdfColors.red700
                            : PdfColors.green700,
                      ),
                    ],
                  );
                }),
                // Total row
                pw.TableRow(
                  decoration: pw.BoxDecoration(
                    color: PdfColors.blue100,
                    border: pw.Border(
                      top: pw.BorderSide(color: PdfColors.blue700, width: 2),
                    ),
                  ),
                  children: [
                    _pdfCell(
                      'Total',
                      isHeader: true,
                      fontWeight: pw.FontWeight.bold,
                    ),
                    _pdfCell('', isHeader: true),
                    _pdfCell(
                      '$totalNewspapers',
                      isHeader: true,
                      isCentered: true,
                      fontWeight: pw.FontWeight.bold,
                    ),
                    _pdfCell(
                      '$totalReturns',
                      isHeader: true,
                      isCentered: true,
                      fontWeight: pw.FontWeight.bold,
                    ),
                    _pdfCell(
                      'Rs ${totalReceived.toStringAsFixed(0)}',
                      isHeader: true,
                      isCentered: true,
                      fontWeight: pw.FontWeight.bold,
                    ),
                    _pdfCell(
                      'Rs ${totalPending.toStringAsFixed(0)}',
                      isHeader: true,
                      isCentered: true,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 16),
            pw.Text(
              'Total Customers: ${_filteredCustomers.length}',
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'Generated on: ${dateFormat.format(DateTime.now())}',
              style: const pw.TextStyle(fontSize: 10),
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  pw.Widget _pdfCell(
    String text, {
    bool isHeader = false,
    bool isCentered = false,
    pw.FontWeight? fontWeight,
    PdfColor? textColor,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      alignment: isCentered ? pw.Alignment.center : pw.Alignment.centerLeft,
      child: pw.Text(
        text,
        textAlign: isCentered ? pw.TextAlign.center : pw.TextAlign.left,
        style: pw.TextStyle(
          color: textColor ?? (isHeader ? PdfColors.white : PdfColors.black),
          fontWeight:
              fontWeight ??
              (isHeader ? pw.FontWeight.bold : pw.FontWeight.normal),
          fontSize: isHeader ? 9 : 8,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('History & Reports'),
        backgroundColor: Colors.blue.shade700,
        foregroundColor: Colors.white,
        actions: [
          if (_filteredCustomers.isNotEmpty) ...[
            IconButton(
              icon: const Icon(Icons.share),
              tooltip: 'Share Receipt',
              onPressed: _shareReceipt,
            ),
            IconButton(
              icon: const Icon(Icons.print),
              tooltip: 'Print Receipt',
              onPressed: _printReceipt,
            ),
          ],
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Date Filter Section
                Container(
                  padding: const EdgeInsets.all(16),
                  color: Colors.grey.shade100,
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: _selectStartDate,
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.grey),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.calendar_today, size: 20),
                                    const SizedBox(width: 8),
                                    Text(
                                      _startDate == null
                                          ? 'Start Date'
                                          : DateFormat(
                                              'dd/MM/yyyy',
                                            ).format(_startDate!),
                                      style: TextStyle(
                                        color: _startDate == null
                                            ? Colors.grey
                                            : Colors.black,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: InkWell(
                              onTap: _selectEndDate,
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.grey),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.calendar_today, size: 20),
                                    const SizedBox(width: 8),
                                    Text(
                                      _endDate == null
                                          ? 'End Date'
                                          : DateFormat(
                                              'dd/MM/yyyy',
                                            ).format(_endDate!),
                                      style: TextStyle(
                                        color: _endDate == null
                                            ? Colors.grey
                                            : Colors.black,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_startDate != null || _endDate != null) ...[
                        const SizedBox(height: 8),
                        TextButton.icon(
                          onPressed: _clearFilters,
                          icon: const Icon(Icons.clear),
                          label: const Text('Clear Filters'),
                        ),
                      ],
                    ],
                  ),
                ),

                // Summary Card
                if (_filteredCustomers.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    color: Colors.blue.shade50,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _SummaryItem(
                          label: 'Customers',
                          value: '${_filteredCustomers.length}',
                          icon: Icons.people,
                          color: Colors.blue,
                        ),
                        _SummaryItem(
                          label: 'Amount Due',
                          value:
                              'Rs ${_filteredCustomers.where((c) => _getBalance(c) > 0).fold(0.0, (sum, c) => sum + _getBalance(c)).toStringAsFixed(0)}',
                          icon: Icons.arrow_upward,
                          color: Colors.red,
                        ),
                        _SummaryItem(
                          label: 'Total Pending',
                          value:
                              'Rs ${_filteredCustomers.where((c) => _getBalance(c) <= 0).fold(0.0, (sum, c) => sum + _getBalance(c).abs()).toStringAsFixed(0)}',
                          icon: Icons.arrow_downward,
                          color: Colors.green,
                        ),
                      ],
                    ),
                  ),

                // Customer List - Table Format
                Expanded(
                  child: _filteredCustomers.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.history,
                                size: 64,
                                color: Colors.grey.shade400,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                _startDate != null || _endDate != null
                                    ? 'No transactions found in selected period'
                                    : 'No customers yet',
                                style: TextStyle(
                                  fontSize: 18,
                                  color: Colors.grey.shade600,
                                ),
                              ),
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _loadData,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.vertical,
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: _buildTable(),
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildTable() {
    // Calculate totals
    int totalNewspapers = 0;
    int totalReturns = 0;
    double totalReceived = 0;
    double totalPending = 0;

    for (final customer in _filteredCustomers) {
      totalNewspapers += customer.totalNewspapersBought;
      totalReturns += customer.totalNewspapersReturned;
      totalReceived += customer.totalPaymentReceived;
      final balance = _getBalance(customer);
      if (balance > 0) {
        totalPending += balance; // Owed
      } else {
        totalPending += balance.abs(); // Pending (already paid)
      }
    }

    final totalWidth = MediaQuery.of(context).size.width - 16;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        width: totalWidth > 540 ? totalWidth : 540,
        child: Table(
          border: TableBorder.all(color: Colors.blue.shade700, width: 1.5),
          columnWidths: {
            0: const FixedColumnWidth(50), // S.No.
            1: const FixedColumnWidth(120), // Name
            2: const FixedColumnWidth(80), // No. New
            3: const FixedColumnWidth(70), // No. / (Returns)
            4: const FixedColumnWidth(110), // Received money
            5: const FixedColumnWidth(110), // Pending money
          },
          children: [
            // Header Row
            TableRow(
              decoration: BoxDecoration(color: Colors.blue.shade700),
              children: [
                _buildTableCell('S.No.', isHeader: true),
                _buildTableCell('Name', isHeader: true),
                _buildTableCell('No.\nNew', isHeader: true, isCentered: true),
                _buildTableCell('No.\n/', isHeader: true, isCentered: true),
                _buildTableCell(
                  'Received\nmoney',
                  isHeader: true,
                  isCentered: true,
                ),
                _buildTableCell(
                  'Pending\nmoney',
                  isHeader: true,
                  isCentered: true,
                ),
              ],
            ),
            // Data Rows
            ...List.generate(_filteredCustomers.length, (index) {
              final customer = _filteredCustomers[index];
              final balance = _getBalance(customer);
              final isOwed = balance > 0;
              final pendingAmount = balance.abs();

              return TableRow(
                decoration: BoxDecoration(
                  color: index % 2 == 0 ? Colors.white : Colors.grey.shade50,
                ),
                children: [
                  _buildTableCell('${index + 1}', isCentered: true),
                  _buildTableCell(customer.name),
                  _buildTableCell(
                    '${customer.totalNewspapersBought}',
                    isCentered: true,
                  ),
                  _buildTableCell(
                    '${customer.totalNewspapersReturned}',
                    isCentered: true,
                  ),
                  _buildTableCell(
                    'Rs ${customer.totalPaymentReceived.toStringAsFixed(0)}',
                    isCentered: true,
                  ),
                  _buildTableCell(
                    'Rs ${pendingAmount.toStringAsFixed(0)}',
                    isCentered: true,
                    textColor: isOwed
                        ? Colors.red.shade700
                        : Colors.green.shade700,
                  ),
                ],
              );
            }),
            // Total Row
            TableRow(
              decoration: BoxDecoration(
                color: Colors.blue.shade100,
                border: Border(
                  top: BorderSide(color: Colors.blue.shade700, width: 2),
                ),
              ),
              children: [
                _buildTableCell(
                  'Total',
                  isHeader: true,
                  fontWeight: FontWeight.bold,
                ),
                _buildTableCell('', isHeader: true),
                _buildTableCell(
                  '$totalNewspapers',
                  isHeader: true,
                  isCentered: true,
                  fontWeight: FontWeight.bold,
                ),
                _buildTableCell(
                  '$totalReturns',
                  isHeader: true,
                  isCentered: true,
                  fontWeight: FontWeight.bold,
                ),
                _buildTableCell(
                  'Rs ${totalReceived.toStringAsFixed(0)}',
                  isHeader: true,
                  isCentered: true,
                  fontWeight: FontWeight.bold,
                ),
                _buildTableCell(
                  'Rs ${totalPending.toStringAsFixed(0)}',
                  isHeader: true,
                  isCentered: true,
                  fontWeight: FontWeight.bold,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTableCell(
    String text, {
    bool isHeader = false,
    bool isCentered = false,
    FontWeight? fontWeight,
    Color? textColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      alignment: isCentered ? Alignment.center : Alignment.centerLeft,
      child: Text(
        text,
        textAlign: isCentered ? TextAlign.center : TextAlign.left,
        style: TextStyle(
          color: textColor ?? (isHeader ? Colors.white : Colors.black),
          fontWeight:
              fontWeight ?? (isHeader ? FontWeight.bold : FontWeight.normal),
          fontSize: isHeader ? 13 : 12,
        ),
      ),
    );
  }
}

class _SummaryItem extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _SummaryItem({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icon, color: color, size: 24),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        Text(
          label,
          style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
        ),
      ],
    );
  }
}
