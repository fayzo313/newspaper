import 'package:flutter/material.dart';
import '../services/settin_service.dart';
import 'home_screen.dart';

class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  // ── Design tokens ──────────────────────────────────────────────────
  static const _primary      = Color(0xFF1E3A8A);
  static const _primaryLight = Color(0xFF2563EB);
  static const _surface      = Color(0xFFF1F5F9);
  static const _textSecondary = Color(0xFF64748B);

  final _pinController = TextEditingController();
  final _pinService = PinService();
  final _focusNode = FocusNode();

  bool _unlocking = false;
  bool _showError = false;

  Future<void> _unlock() async {
    final entered = _pinController.text.trim();

    if (entered.length != 4 || int.tryParse(entered) == null) {
      _triggerError('Enter a 4-digit PIN');
      return;
    }

    setState(() {
      _unlocking = true;
      _showError = false;
    });

    bool ok = false;
    try {
      ok = await _pinService.verifyPin(entered);
    } catch (_) {
      if (mounted) {
        setState(() => _unlocking = false);
        _triggerError('Verification failed. Try again.');
      }
      return;
    }

    if (!mounted) return;

    if (ok) {
      // Navigate first — do NOT call setState after this
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      );
    } else {
      setState(() => _unlocking = false);
      _triggerError('Wrong PIN');
    }
  }

  void _triggerError(String msg) {
    setState(() => _showError = true);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Text(msg),
          ],
        ),
        backgroundColor: const Color(0xFFDC2626),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  @override
  void dispose() {
    _pinController.dispose();
    _focusNode.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [_primary, _primaryLight, Color(0xFF3B82F6)],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // ── Lock icon with glow ──
                    Container(
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.15),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.15),
                            blurRadius: 30,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.lock_rounded,
                        size: 42,
                        color: Colors.white,
                      ),
                    ),

                    const SizedBox(height: 24),

                    // ── Title ──
                    const Text(
                      'Salam News Agency',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Enter your PIN to continue',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withValues(alpha: 0.75),
                      ),
                    ),

                    const SizedBox(height: 36),

                    // ── Card ──
                    Container(
                        padding: const EdgeInsets.all(28),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.12),
                              blurRadius: 30,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // ── PIN field ──
                            TextField(
                              controller: _pinController,
                              focusNode: _focusNode,
                              keyboardType: TextInputType.number,
                              maxLength: 4,
                              obscureText: true,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 12,
                                color: Color(0xFF0F172A),
                              ),
                              decoration: InputDecoration(
                                counterText: '',
                                hintText: '• • • •',
                                hintStyle: TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w400,
                                  letterSpacing: 12,
                                  color: Colors.grey.shade300,
                                ),
                                filled: true,
                                fillColor: _showError
                                    ? const Color(0xFFFEF2F2)
                                    : _surface,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 18,
                                  horizontal: 20,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide.none,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(
                                    color: _showError
                                        ? const Color(0xFFDC2626)
                                            .withValues(alpha: 0.4)
                                        : Colors.transparent,
                                    width: 1.5,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(
                                    color: _showError
                                        ? const Color(0xFFDC2626)
                                        : _primaryLight,
                                    width: 2,
                                  ),
                                ),
                              ),
                              onChanged: (_) {
                                if (_showError) {
                                  setState(() => _showError = false);
                                }
                              },
                              onSubmitted: (_) => _unlock(),
                            ),

                            const SizedBox(height: 20),

                            // ── Unlock button ──
                            SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: ElevatedButton(
                                onPressed: _unlocking ? null : _unlock,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _primary,
                                  foregroundColor: Colors.white,
                                  disabledBackgroundColor:
                                      _primary.withValues(alpha: 0.6),
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                child: _unlocking
                                    ? const SizedBox(
                                        height: 20,
                                        width: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          valueColor:
                                              AlwaysStoppedAnimation<Color>(
                                                  Colors.white),
                                        ),
                                      )
                                    : const Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(Icons.lock_open_rounded,
                                              size: 20),
                                          SizedBox(width: 8),
                                          Text(
                                            'Unlock',
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ),

                            const SizedBox(height: 16),

                            // ── Hint ──
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: _surface,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.info_outline_rounded,
                                      size: 14, color: _textSecondary),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Default PIN: 1234',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: _textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}