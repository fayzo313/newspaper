class Customer {
  final String id;
  final String name;
  final String phoneNumber;
  final List<Transaction> transactions;

  Customer({
    required this.id,
    required this.name,
    required this.phoneNumber,
    required this.transactions,
  });

  // Calculate total newspapers bought
  int get totalNewspapersBought {
    return transactions
        .where((t) => t.type == TransactionType.purchase)
        .fold(0, (sum, t) => sum + t.quantity);
  }

  // Calculate total newspapers returned
  int get totalNewspapersReturned {
    return transactions
        .where((t) => t.type == TransactionType.return_)
        .fold(0, (sum, t) => sum + t.quantity);
  }

  // Calculate total payment received (only actual payments, not opening balance)
  double get totalPaymentReceived {
    return transactions
        .where((t) => t.type == TransactionType.payment)
        .fold(0.0, (sum, t) => sum + t.amount);
  }

  // Get opening balance (pending balance from hard form)
  // Positive = money already paid/available, Negative = money owed
  double get openingBalance {
    return transactions
        .where((t) => t.type == TransactionType.openingBalance)
        .fold(0.0, (sum, t) => sum + t.amount);
  }

  // Calculate current balance (money left with customer)
  // Takes global price as parameter
  // Formula: totalCost + opening - payments
  // When customer buys newspapers, the money is ADDED to pending balance
  // Pending balance: negative = money owed (adds to total), positive = money paid (reduces total)
  double getCurrentBalance(double globalPrice) {
    final totalCost = (totalNewspapersBought - totalNewspapersReturned) * globalPrice;
    final payments = totalPaymentReceived;
    final opening = openingBalance;
    
    // Formula: totalCost + opening - payments
    // When customer purchases newspapers, the cost is ADDED
    // Pending balance is ADDED to the total cost, then payments are subtracted
    return totalCost + opening - payments;
  }

  // Convert to JSON for storage (backward compatibility - price field kept but not used)
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'phoneNumber': phoneNumber,
      'transactions': transactions.map((t) => t.toJson()).toList(),
    };
  }

  // Create from JSON (backward compatibility - price field ignored)
  factory Customer.fromJson(Map<String, dynamic> json) {
    return Customer(
      id: json['id'] as String,
      name: json['name'] as String,
      phoneNumber: json['phoneNumber'] as String,
      transactions: (json['transactions'] as List<dynamic>?)
              ?.map((t) => Transaction.fromJson(t as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }

  // Create a copy with updated fields
  Customer copyWith({
    String? id,
    String? name,
    String? phoneNumber,
    List<Transaction>? transactions,
  }) {
    return Customer(
      id: id ?? this.id,
      name: name ?? this.name,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      transactions: transactions ?? this.transactions,
    );
  }
}

enum TransactionType {
  purchase, // Buying newspapers
  return_, // Returning newspapers
  payment, // Making payment
  openingBalance, // Opening balance from hard form
}

class Transaction {
  final String id;
  final TransactionType type;
  final int quantity; // For purchase/return
  final double amount; // For payment
  final DateTime date;
  final String? notes;

  Transaction({
    required this.id,
    required this.type,
    this.quantity = 0,
    this.amount = 0.0,
    required this.date,
    this.notes,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type.name,
      'quantity': quantity,
      'amount': amount,
      'date': date.toIso8601String(),
      'notes': notes,
    };
  }

  factory Transaction.fromJson(Map<String, dynamic> json) {
    return Transaction(
      id: json['id'] as String,
      type: TransactionType.values.firstWhere(
        (e) => e.name == json['type'],
        orElse: () => TransactionType.purchase,
      ),
      quantity: json['quantity'] as int? ?? 0,
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
      date: DateTime.parse(json['date'] as String),
      notes: json['notes'] as String?,
    );
  }
}

