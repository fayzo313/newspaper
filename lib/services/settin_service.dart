import 'package:shared_preferences/shared_preferences.dart';

class PinService {
  static const String _pinKey = 'app_pin';
  static const String _editPasswordKey = 'edit_password';
  static const String defaultPin = '1234';
  static const String defaultEditPassword = '1234';

  // ── App lock PIN ──────────────────────────────────────
  Future<String> getPin() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_pinKey) ?? defaultPin;
  }

  Future<void> setPin(String newPin) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pinKey, newPin);
  }

  Future<bool> verifyPin(String enteredPin) async {
    final saved = await getPin();
    return enteredPin == saved;
  }

  // ── Edit password (protects customer edit button) ─────
  Future<String> getEditPassword() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_editPasswordKey) ?? defaultEditPassword;
  }

  Future<void> setEditPassword(String newPassword) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_editPasswordKey, newPassword);
  }

  Future<bool> verifyEditPassword(String entered) async {
    final saved = await getEditPassword();
    return entered == saved;
  }
}