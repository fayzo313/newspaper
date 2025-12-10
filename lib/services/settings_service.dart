import 'package:cloud_firestore/cloud_firestore.dart';

class SettingsService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final String _collectionName = 'settings';
  final String _documentId = 'app_settings';
  static const double _defaultPrice = 18.0; // Default price: Rs 18

  // Get the global newspaper price
  Future<double> getNewspaperPrice() async {
    try {
      final doc = await _firestore
          .collection(_collectionName)
          .doc(_documentId)
          .get();

      if (!doc.exists) {
        // Set default price if document doesn't exist
        await setNewspaperPrice(_defaultPrice);
        return _defaultPrice;
      }

      final data = doc.data();
      return (data?['newspaperPrice'] as num?)?.toDouble() ?? _defaultPrice;
    } catch (e) {
      return _defaultPrice;
    }
  }

  // Stream newspaper price for real-time updates
  Stream<double> getNewspaperPriceStream() {
    return _firestore
        .collection(_collectionName)
        .doc(_documentId)
        .snapshots()
        .map((doc) {
      if (!doc.exists) {
        return _defaultPrice;
      }
      final data = doc.data();
      return (data?['newspaperPrice'] as num?)?.toDouble() ?? _defaultPrice;
    });
  }

  // Set the global newspaper price
  Future<void> setNewspaperPrice(double price) async {
    try {
      await _firestore.collection(_collectionName).doc(_documentId).set({
        'newspaperPrice': price,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      rethrow;
    }
  }

  // Reset to default price
  Future<void> resetToDefault() async {
    await setNewspaperPrice(_defaultPrice);
  }
}
