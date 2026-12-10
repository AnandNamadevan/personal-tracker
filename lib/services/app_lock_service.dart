import 'package:local_auth/local_auth.dart';

/// Thin wrapper over local_auth for the optional app lock. Falls back to the
/// device PIN/pattern/password when no biometric is enrolled.
class AppLockService {
  AppLockService._();
  static final AppLockService instance = AppLockService._();

  final LocalAuthentication _auth = LocalAuthentication();

  /// True when the device can do biometric *or* device-credential auth.
  Future<bool> get isAvailable async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// Prompt the user to unlock. Returns true only on a successful auth.
  Future<bool> authenticate() async {
    try {
      return await _auth.authenticate(
        localizedReason: 'Unlock Personal Tracker',
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
        ),
      );
    } catch (_) {
      return false;
    }
  }
}
