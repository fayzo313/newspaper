class Customer {
  final String id;
  final String name;
  final String phoneNumber;
  final List<Transaction> transactions;
  final int dailyOrder;      // default papers per day
  final int tomorrowOrder;   // one-time scheduled quantity for tomorrow (resets after billing)

  Customer({
    required this.id,
    required this.name,
    required this.phoneNumber,
    required this.transactions,
    this.dailyOrder = 0,
    this.tomorrowOrder = 0,
  });

  // Calculate total newspapers bought
  int get totalNewspapersBought {
    return transactions
        .where((t) => t.type == TransactionType.purchase)
        .fold(0, (acc, t) => acc + t.quantity);
  }

  // Calculate total newspapers returned
  int get totalNewspapersReturned {
    return transactions
        .where((t) => t.type == TransactionType.return_)
        .fold(0, (acc, t) => acc + t.quantity);
  }

  // Calculate total payment received (only actual payments, not opening balance)
  double get totalPaymentReceived {
    return transactions
        .where((t) => t.type == TransactionType.payment)
        .fold(0.0, (acc, t) => acc + t.amount);
  }

  // Get opening balance (pending balance from hard form)
  double get openingBalance {
    return transactions
        .where((t) => t.type == TransactionType.openingBalance)
        .fold(0.0, (acc, t) => acc + t.amount);
  }

  double getCurrentBalance(double globalPrice) {
    final totalCost = (totalNewspapersBought - totalNewspapersReturned) * globalPrice;
    return totalCost + openingBalance - totalPaymentReceived;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'phoneNumber': phoneNumber,
      'transactions': transactions.map((t) => t.toJson()).toList(),
      'dailyOrder': dailyOrder,
      'tomorrowOrder': tomorrowOrder,
    };
  }

  factory Customer.fromJson(Map<String, dynamic> json) {
    return Customer(
      id: json['id'] as String,
      name: json['name'] as String,
      phoneNumber: json['phoneNumber'] as String,
      transactions: (json['transactions'] as List<dynamic>?)
              ?.map((t) => Transaction.fromJson(t as Map<String, dynamic>))
              .toList() ??
          [],
      dailyOrder: json['dailyOrder'] as int? ?? 0,
      tomorrowOrder: json['tomorrowOrder'] as int? ?? 0,
    );
  }

  Customer copyWith({
    String? id,
    String? name,
    String? phoneNumber,
    List<Transaction>? transactions,
    int? dailyOrder,
    int? tomorrowOrder,
  }) {
    return Customer(
      id: id ?? this.id,
      name: name ?? this.name,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      transactions: transactions ?? this.transactions,
      dailyOrder: dailyOrder ?? this.dailyOrder,
      tomorrowOrder: tomorrowOrder ?? this.tomorrowOrder,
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
