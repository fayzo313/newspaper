import 'package:flutter/material.dart';
import '../models/customer.dart';
import '../services/customer_service.dart';
import '../services/settings_service.dart';
import 'customer_detail_screen.dart';
import 'add_customer_screen.dart';
import 'admin_screen.dart';
import 'history_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final CustomerService _customerService = CustomerService();
  final SettingsService _settingsService = SettingsService();
  final TextEditingController _searchController = TextEditingController();
  String _appliedQuery = '';

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Customer> _filterCustomers(List<Customer> customers, String query) {
    final trimmed = query.trim().toLowerCase();
    if (trimmed.isEmpty) {
      return List<Customer>.from(customers);
    }
    // If the query is a number, treat it as serial number (S.No. in list)
    final serial = int.tryParse(trimmed);
    if (serial != null) {
      if (serial >= 1 && serial <= customers.length) {
        return [customers[serial - 1]];
      }
      return [];
    }

    // Otherwise, search by name
    return customers
        .where((customer) => customer.name.toLowerCase().contains(trimmed))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Salam News Agency',style: TextStyle(fontWeight: FontWeight.bold),),
        backgroundColor: Colors.blue.shade700,
        foregroundColor: Colors.white,
        elevation: 2,
        actions: [
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: 'History & Reports',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const HistoryScreen(),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.admin_panel_settings),
            tooltip: 'Admin Settings',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const AdminScreen(),
                ),
              );
            },
          ),
        ],
      ),
      body: StreamBuilder<double>(
        stream: _settingsService.getNewspaperPriceStream(),
        builder: (context, priceSnapshot) {
          final globalPrice = priceSnapshot.data ?? 18.0;

          return StreamBuilder<List<Customer>>(
            stream: _customerService.getCustomersStream(),
            builder: (context, customersSnapshot) {
              if (customersSnapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              if (customersSnapshot.hasError) {
                return Center(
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
                        'Error loading customers',
                        style: TextStyle(color: Colors.red.shade700),
                      ),
                      const SizedBox(height: 8),
                      ElevatedButton(
                        onPressed: () => setState(() {}),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                );
              }

              final customers = customersSnapshot.data ?? [];
              final filteredCustomers = _filterCustomers(
                customers,
                _appliedQuery,
              );

              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: 'Search by name or serial number',
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_appliedQuery.isNotEmpty)
                              IconButton(
                                icon: const Icon(Icons.clear),
                                tooltip: 'Clear',
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() {
                                    _appliedQuery = '';
                                  });
                                },
                              ),
                            IconButton(
                              icon: const Icon(Icons.arrow_forward),
                              tooltip: 'Search',
                              onPressed: () {
                                setState(() {
                                  _appliedQuery = _searchController.text;
                                });
                              },
                            ),
                          ],
                        ),
                        filled: true,
                        fillColor: Colors.grey.shade100,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: () async {
                        // Force refresh by rebuilding
                        setState(() {});
                      },
                      child: _buildCustomerList(
                        filteredCustomers,
                        globalPrice,
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => const AddCustomerScreen(),
            ),
          );
        },
        backgroundColor: Colors.blue.shade700,
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }

  Widget _buildCustomerList(List<Customer> customers, double globalPrice) {
    if (customers.isEmpty && _searchController.text.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 80),
          _buildMessage(
            icon: Icons.people_outline,
            title: 'No customers yet',
            subtitle: 'Tap the + button to add your first customer',
          ),
        ],
      );
    }

    if (customers.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        children: [
          _buildMessage(
            icon: Icons.search_off,
            title: 'No matching customers',
            subtitle: 'Try a different name.',
          ),
        ],
      );
    }

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(8),
      itemCount: customers.length,
      itemBuilder: (context, index) {
        final customer = customers[index];
        final balance = customer.getCurrentBalance(globalPrice);
        final isOwed = balance > 0;

        return Card(
          margin: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 4,
          ),
          elevation: 2,
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor:
                  isOwed ? Colors.red.shade100 : Colors.green.shade100,
              child: Icon(
                Icons.person,
                color: isOwed ? Colors.red.shade700 : Colors.green.shade700,
              ),
            ),
            title: Text(
              '${index + 1}. ${customer.name}',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Text(
                  customer.phoneNumber,
                  style: TextStyle(
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      isOwed ? Icons.arrow_upward : Icons.arrow_downward,
                      size: 14,
                      color: isOwed
                          ? Colors.red.shade700
                          : Colors.green.shade700,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isOwed
                          ? 'To Pay: Rs ${balance.toStringAsFixed(2)}'
                          : 'Paid: Rs ${balance.abs().toStringAsFixed(2)}',
                      style: TextStyle(
                        color: isOwed
                            ? Colors.red.shade700
                            : Colors.green.shade700,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${customer.totalNewspapersBought - customer.totalNewspapersReturned} papers',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => CustomerDetailScreen(
                    customerId: customer.id,
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildMessage({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 64,
            color: Colors.grey.shade400,
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: TextStyle(
              fontSize: 18,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey.shade500,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
