import 'package:flutter/material.dart';
import '../models/customer.dart';

class AddTransactionDialog extends StatefulWidget {
  final TransactionType type;

  const AddTransactionDialog({super.key, required this.type});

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

  void _submit() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final result = <String, dynamic>{};

    if (widget.type == TransactionType.payment) {
      result['amount'] = double.tryParse(_amountController.text) ?? 0.0;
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
                    keyboardType: TextInputType.number,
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
                      if (quantity == null || quantity <= 0) {
                        return 'Please enter a valid quantity';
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

