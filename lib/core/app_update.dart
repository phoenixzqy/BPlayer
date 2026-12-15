class AppUpdate {
  const AppUpdate(this.version, this.url, this.bytes, this.sha256);
  final String version;
  final Uri url;
  final int bytes;
  final String sha256;
}

abstract interface class UpdateService {
  bool get portableInstall;
  Future<AppUpdate?> check();
  Future<void> install(AppUpdate update);
}
