import 'package:flutter/foundation.dart';
import '../../core/cache.dart';
import '../../core/models.dart';
import '../downloads/download_controller.dart';

class CacheController extends ChangeNotifier {
  CacheController(this.downloads, {this.artwork});
  final DownloadController downloads;
  final ArtworkCache? artwork;
  CacheUsage? usage;
  bool busy = false;
  bool _disposed = false;

  Future<void> refresh() => _run(clear: false);
  Future<void> clear() => _run(clear: true);

  Future<void> _run({required bool clear}) async {
    if (busy || _disposed) {
      throw const AppFailure.localized(MessageKey.downloadBusy);
    }
    busy = true;
    notifyListeners();
    try {
      if (clear) {
        await downloads.clearIncomplete();
        artwork?.clearCachedArtwork();
      }
      final disk = await downloads.storageUsage();
      usage = CacheUsage(
        artworkBytes: artwork?.cachedBytes ?? 0,
        artworkEntries: artwork?.cachedEntries ?? 0,
        incompleteBytes: disk.incompleteBytes,
        offlineBytes: disk.offlineBytes,
      );
    } catch (_) {
      usage = null;
      rethrow;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
