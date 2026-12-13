typedef ClearUiArtifacts = Future<void> Function();
typedef CompleteLogout = Future<void> Function();

class AuthUiBridge {
  AuthUiBridge._();

  static ClearUiArtifacts? _clearLoginArtifacts;
  static ClearUiArtifacts? _clearPrinterArtifacts;
  static CompleteLogout? _completeLogout;

  static void configure({
    required ClearUiArtifacts clearLoginArtifacts,
    required ClearUiArtifacts clearPrinterArtifacts,
    required CompleteLogout completeLogout,
  }) {
    _clearLoginArtifacts = clearLoginArtifacts;
    _clearPrinterArtifacts = clearPrinterArtifacts;
    _completeLogout = completeLogout;
  }

  static Future<void> clearSessionArtifacts() async {
    await _clearLoginArtifacts?.call();
    await _clearPrinterArtifacts?.call();
  }

  static Future<void> completeLogout() async {
    await _completeLogout?.call();
  }
}
