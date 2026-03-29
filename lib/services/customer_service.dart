import 'package:cloud_firestore/cloud_firestore.dart' hide Transaction;
import '../models/customer.dart';

class CustomerService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final String _collectionName = 'customers';

  // Get all customers
  Future<List<Customer>> getCustomers() async {
    try {
      final snapshot = await _firestore.collection(_collectionName).get();
      return snapshot.docs
          .map((doc) => Customer.fromJson({
                'id': doc.id,
                ...doc.data(),
              }))
          .toList();
    } catch (e) {
      return [];
    }
  }
  Future<void> updateTransaction(String customerId, Transaction updatedTx) async {
    // 1) Get customer (you already have getCustomerStream in your service)
    final customer = await getCustomerStream(customerId).first;

    if (customer == null) {
      throw Exception('Customer not found');
    }

    // 2) Replace transaction by ID (NOT ADD)
    final updatedList = customer.transactions.map((t) {
      if (t.id == updatedTx.id) return updatedTx; // ✅ replace
      return t;
    }).toList();

    // 3) Save updated customer (you already have updateCustomer)
    final updatedCustomer = customer.copyWith(transactions: updatedList);

    await updateCustomer(updatedCustomer);
  }

  // Stream customers for real-time updates
  Stream<List<Customer>> getCustomersStream() {
    return _firestore
        .collection(_collectionName)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => Customer.fromJson({
                  'id': doc.id,
                  ...doc.data(),
                }))
            .toList());
  }

  // Save all customers (for migration purposes)
  Future<void> saveCustomers(List<Customer> customers) async {
    final batch = _firestore.batch();
    for (var customer in customers) {
      final docRef = _firestore.collection(_collectionName).doc(customer.id);
      batch.set(docRef, {
        'name': customer.name,
        'phoneNumber': customer.phoneNumber,
        'transactions': customer.transactions.map((t) => t.toJson()).toList(),
      });
    }
    await batch.commit();
  }

  // Add a new customer
  Future<void> addCustomer(Customer customer) async {
    try {
      await _firestore.collection(_collectionName).doc(customer.id).set({
        'name': customer.name,
        'phoneNumber': customer.phoneNumber,
        'transactions': customer.transactions.map((t) => t.toJson()).toList(),
        'dailyOrder': customer.dailyOrder,
        'tomorrowOrder': customer.tomorrowOrder,
      });
    } catch (e) {
      rethrow;
    }
  }

  // Update an existing customer
  Future<void> updateCustomer(Customer customer) async {
    try {
      await _firestore.collection(_collectionName).doc(customer.id).update({
        'name': customer.name,
        'phoneNumber': customer.phoneNumber,
        'transactions': customer.transactions.map((t) => t.toJson()).toList(),
        'dailyOrder': customer.dailyOrder,
        'tomorrowOrder': customer.tomorrowOrder,
      });
    } catch (e) {
      rethrow;
    }
  }

  // Update only the daily order quantity
  Future<void> updateDailyOrder(String customerId, int qty) async {
    await _firestore
        .collection(_collectionName)
        .doc(customerId)
        .update({'dailyOrder': qty});
  }

  // Set tomorrow's scheduled order
  Future<void> updateTomorrowOrder(String customerId, int qty) async {
    await _firestore
        .collection(_collectionName)
        .doc(customerId)
        .update({'tomorrowOrder': qty});
  }

  // Delete a customer
  Future<void> deleteCustomer(String customerId) async {
    try {
      await _firestore.collection(_collectionName).doc(customerId).delete();
    } catch (e) {
      rethrow;
    }
  }

  // Add transaction to a customer
  Future<void> addTransaction(String customerId, Transaction transaction) async {
    try {
      final customerDoc = await _firestore
          .collection(_collectionName)
          .doc(customerId)
          .get();

      if (!customerDoc.exists) {
        throw Exception('Customer not found');
      }

      final data = customerDoc.data()!;
      final transactions = (data['transactions'] as List<dynamic>?)
              ?.map((t) => Transaction.fromJson(t as Map<String, dynamic>))
              .whereType<Transaction>()
              .toList() ??
          [];

      transactions.add(transaction);

      await _firestore.collection(_collectionName).doc(customerId).update({
        'transactions': transactions.map((t) => t.toJson()).toList(),
      });
    } catch (e) {
      rethrow;
    }
  }

  // Get a single customer by ID
  Future<Customer?> getCustomerById(String customerId) async {
    try {
      final doc = await _firestore
          .collection(_collectionName)
          .doc(customerId)
          .get();

      if (!doc.exists) {
        return null;
      }

      return Customer.fromJson({
        'id': doc.id,
        ...doc.data()!,
      });
    } catch (e) {
      return null;
    }
  }

  // Stream a single customer by ID for real-time updates
  Stream<Customer?> getCustomerStream(String customerId) {
    return _firestore
        .collection(_collectionName)
        .doc(customerId)
        .snapshots()
        .map((doc) {
      if (!doc.exists) {
        return null;
      }
      try {
        return Customer.fromJson({
          'id': doc.id,
          ...doc.data()!,
        });
      } catch (e) {
        return null;
      }
    });
  }
}
