class DownloadScheduleState {
  const DownloadScheduleState({
    this.nextStart,
    this.bucketStart,
    this.starts = 0,
    this.cooldownUntil,
  });
  final DateTime? nextStart;
  final DateTime? bucketStart;
  final int starts;
  final DateTime? cooldownUntil;
}

abstract interface class DownloadScheduleStore {
  Future<DownloadScheduleState?> read();
  Future<void> write(DownloadScheduleState state);
}
