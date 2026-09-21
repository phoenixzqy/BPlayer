/// Stable presentation identities. Domain code never depends on a UI locale.
enum MessageKey {
  bilibiliDownloadNotPermitted(
    'Bilibili has not affirmatively authorized offline audio for this item. Paid, restricted, protected, and cache-disabled items are not downloaded.',
  ),
  bilibiliVideoUnavailable(
    'No permitted compatible AVC video up to 720p is available.',
  ),
  bilibiliProtectedMedia('Protected or restricted media is not supported.'),
  videoUnavailable('No playable video is available for this chapter.'),
  videoPresentationFailed('The video display setting could not be changed.'),
  sourceSyncHistoryLimit(
    'Source sync history reached its safety limit. Create a new album to sync this source.',
  ),
  mobileAudioFocusDenied(
    'Audio focus was denied. Finish the call or other audio, then try again.',
  ),
  mobileAudioFailed('The system audio session failed. Try playing again.'),
  sourceSyncUnavailable('This album has no complete source baseline to sync.'),
  sourceSyncIncomplete(
    'The source snapshot is incomplete. Nothing was changed.',
  ),
  sourceSyncConflict(
    'The album changed or was deleted. Preview the source again.',
  ),
  favoriteLimit('You can save up to 200 local creator favorites.'),
  cacheAudioInUse(
    'This audio is loaded in the player. Select another chapter before removing its saved copy.',
  ),
  cacheUnsafePath(
    'This saved copy is outside managed audio storage. No file was removed.',
  ),
  backupRestoreFailed(
    'The scheduled restore could not finish. Open Backup and restore to retry on restart or cancel it.',
  ),
  backupInvalid(
    'This backup is invalid, damaged, or from an unsupported version. No data was replaced.',
  ),
  backupTooLarge(
    'Backups are limited to 32 MB and the current library limits.',
  ),
  backupRestorePending(
    'A restore is already scheduled. Cancel it before choosing another backup.',
  ),
  backupCancelled(
    'Operation cancelled. An upload may already exist in the cloud; refresh the folder before retrying.',
  ),
  backupFailed('Backup operation failed. Check storage access and try again.'),
  cloudProtocol(
    'The cloud provider returned an unsupported or unsafe response.',
  ),
  cloudSessionExpired(
    'Cloud authorization expired. Connect the account again.',
  ),
  cloudPermission(
    'The cloud provider denied access. Check app approval, folder permissions, and available storage.',
  ),
  cloudConflict(
    'A file or folder with that name already exists. Choose another name.',
  ),
  cloudRateLimited(
    'The cloud provider rate limit was reached. Wait before trying again.',
  ),
  cloudRequestFailed(
    'Cloud request failed. Check your connection and try again.',
  ),
  cloudAuthorizationFailed(
    'Cloud authorization failed or was declined. Connect again to retry.',
  ),
  cloudNotConfigured(
    'This provider is not configured in this build. See the cloud backup setup instructions.',
  ),
  cloudFolderNameInvalid(
    'Enter a folder name of 1–100 characters without path separators or reserved characters.',
  ),
  backupSaved('Backup saved.'),
  backupStaged(
    'Restore scheduled for the next launch. Close and reopen BPlayer to apply it.',
  ),
  backupPendingCancelled(
    'Scheduled restore cancelled. Your current library is unchanged.',
  ),
  backupRollbackMissing('No pre-restore recovery backup is available yet.'),
  followingAccountChanged(
    'The signed-in account changed. Sync following again.',
  ),
  albumMissing('This album no longer exists.'),
  albumEmpty('This album has no chapters.'),
  chapterMissing('This chapter is no longer in the album.'),
  resumeUnavailable(
    'The last listened chapter was removed or changed. Select a chapter explicitly.',
  ),
  nextChapterFailed('The next chapter could not be opened.'),
  historyMoreFailed('More listening history could not be loaded.'),
  historyUpdateFailed('Listening history could not be updated.'),
  untitledAlbum('Untitled album'),
  localListening('My local listening'),
  demoAlbum('The quiet station · DEMO'),
  operationFailed('The operation failed. Please try again.'),
  providerUnavailable(
    'Provider protocol changed or the source is unavailable.',
  ),
  albumLimit('The prototype supports up to 200 albums.'),
  chapterLimit('An album can contain up to 500 chapters.'),
  sessionExpired('Session expired. Scan a new QR code.'),
  sessionRestoreFailed('Could not restore secure session. Retry login.'),
  scanQr('Scan with the official Bilibili app, then confirm.'),
  qrCreateFailed('Unable to create a login QR. Try again.'),
  signedInSecure(
    'Signed in. Credentials are stored in platform secure storage.',
  ),
  qrScanned('Scanned. Confirm in the official app.'),
  qrExpired('QR expired. Generate a new one.'),
  loginFailed('Login failed. No session was accepted. Try a new QR.'),
  loggedOut('Local session removed. Other Bilibili sessions are not revoked.'),
  offlineListLimit(
    'The offline list is limited to 200 items. Remove saved copies before adding more.',
  ),
  offlineUnsupported(
    'Bilibili downloads are unsupported: permission to store this content has not been established.',
  ),
  downloadBusy('One download is active. Wait or cancel it first.'),
  storageLimit(
    'Offline storage is limited to 1 GB; remove files before saving more.',
  ),
  unsupportedContainer('Unsupported local audio container.'),
  fileChanged('File changed during copy. Try again.'),
  saveAudioFailed('Unable to save audio. Check disk space and file access.'),
  downloadUnauthorized(
    'This provider has not supplied an authorized remote download.',
  ),
  waitForCopy('Wait for the active copy before removing files.'),
  riskControl('Bilibili risk control: wait before trying again.'),
  networkFailed(
    'Bilibili network request failed. Check your connection and try again.',
  ),
  unexpectedResponse('Bilibili returned an unexpected response.'),
  loginRequired('Bilibili session expired or login required. Sign in again.'),
  itemUnavailable('This Bilibili item is deleted or unavailable.'),
  restrictedContent(
    'This content is private, region-limited, or requires entitlement.',
  ),
  riskRejected('Bilibili risk control rejected this request. Try later.'),
  requestRejected('Bilibili rejected this request (code {code}).'),
  missingData('Bilibili response is missing expected data.'),
  verificationRequired(
    'Bilibili requires risk verification. Use its official app.',
  ),
  signingUnavailable('Bilibili signing keys are unavailable.'),
  signingChanged('Bilibili signing key format changed.'),
  invalidVideo('Bilibili returned an invalid video identity.'),
  searchLimit('Search is limited to 25 pages.'),
  noChapters('This video has no accessible chapters.'),
  pageMissing('The selected page does not exist.'),
  invalidSource(
    'Use a BV ID or a full HTTPS bilibili.com video/collection URL. Short links are not followed.',
  ),
  unsupportedSource(
    'Unsupported source. Paste a video, favorites fid, season_id, or series_id URL.',
  ),
  invalidCollection('Invalid collection identity.'),
  invalidCreator(
    'Enter a numeric creator UID or an HTTPS space.bilibili.com creator URL.',
  ),
  collectionLimit(
    'This collection exceeds the 100-video preview limit. Import a smaller collection or individual videos.',
  ),
  collectionUnavailable('This collection is empty, private, or unavailable.'),
  importLimit('Collection exceeds the 500-chapter import limit.'),
  noAudio('No permitted DASH audio is available for this account or region.'),
  unsafeMedia('Bilibili returned an unsafe media address.'),
  unexpectedQr('Unexpected login QR response.'),
  noSessionCookies('No valid session cookies returned.'),
  unknownLogin('Unknown login state.'),
  integrityFailed(
    'Downloaded audio failed its size or SHA-256 integrity check.',
  ),
  containerMismatch(
    'Downloaded bytes do not match the authorized audio container.',
  ),
  localFileMissing(
    'This local file has moved or is unavailable. Import it again.',
  ),
  unknownDemo('Unknown demo chapter.'),
  metadataLimit('Download recovery metadata exceeds its size limit.'),
  waitForDownload('Wait for the active download before removing files.'),
  recoveryBusy('Cannot recover downloads while a transfer is active.'),
  remoteBusy('One remote download is already active.'),
  invalidAuthorization(
    'This remote source has no valid, explicit offline authorization.',
  ),
  quotaExceeded(
    'Offline quota exceeded. Remove copies or partial downloads before retrying.',
  ),
  resourceChanged('The server repeatedly changed the download resource.'),
  transferInterrupted(
    'Transfer interrupted. Retry or resume when the connection is available.',
  ),
  serverRejected(
    'The authorized media server rejected the download. No redirects or authentication are followed.',
  ),
  encodedRange('Encoded range responses are not supported.'),
  invalidRange(
    'The server returned a malformed or inconsistent Content-Range.',
  ),
  resourceLengthChanged(
    'The remote resource length changed. Obtain fresh authorization before downloading.',
  ),
  responseTooLarge('The response exceeded the authorized size.'),
  transferIncomplete(
    'Transfer interrupted before the authorized audio was complete.',
  ),
  noAudioDevice(
    'No audio output device is available. Connect speakers or enable audio in your remote desktop session, then try again.',
  ),
  decodeFailed(
    'Media could not be decoded or the stream is unavailable. Try this chapter again.',
  ),
  progressSaveFailed('Listening progress could not be saved.'),
  playbackTimedOut(
    'Media loading timed out. Check the connection and try this chapter again.',
  ),
  playbackFailed(
    'Unable to play this chapter. Check the source or your connection.',
  ),
  historyLoadFailed('Listening history could not be loaded.'),
  historySaveFailed('Listening history could not be saved.'),
  historyClearFailed('Listening history could not be cleared.'),
  settingsSaveFailed(
    'Language preference could not be saved. Please try again.',
  );

  const MessageKey(this.diagnostic);
  final String diagnostic;
}

class AppMessage {
  const AppMessage(this.key, {this.arguments = const {}});
  final MessageKey key;
  final Map<String, Object> arguments;

  /// Locale-independent, safe diagnostics for logs and domain tests.
  String get message {
    var text = key.diagnostic;
    for (final entry in arguments.entries) {
      text = text.replaceAll('{${entry.key}}', '${entry.value}');
    }
    return text;
  }

  @override
  String toString() => message;
}
