class WindowsUpdateInfo {
  final int buildNumber;
  final Uri setupUrl;
  final String digest;
  final int size;

  const WindowsUpdateInfo(
    this.buildNumber,
    this.setupUrl,
    this.digest,
    this.size,
  );
}

class WindowsUpdateService {
  static bool get supported => false;

  Future<WindowsUpdateInfo?> check() async => null;

  Future<void> install(
    WindowsUpdateInfo update,
    void Function(double) onProgress,
  ) async {}
}
