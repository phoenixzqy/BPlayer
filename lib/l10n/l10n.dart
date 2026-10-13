import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/session.dart';
import 'generated/app_localizations.dart';
export 'generated/app_localizations.dart';

extension LocalizedContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
  String failure(Object error) =>
      error is AppFailure ? message(error.presentation) : l10n.operationFailed;

  String message(AppMessage value) => switch (value.key) {
    MessageKey.diagnosticsFailed => l10n.diagnosticsFailed,
    MessageKey.downloadQueueHeld => l10n.downloadQueueHeld,
    MessageKey.bilibiliDownloadNotPermitted =>
      l10n.bilibiliDownloadNotPermitted,
    MessageKey.bilibiliVideoUnavailable => l10n.bilibiliVideoUnavailable,
    MessageKey.bilibiliProtectedMedia => l10n.bilibiliProtectedMedia,
    MessageKey.videoUnavailable => l10n.videoUnavailable,
    MessageKey.videoPresentationFailed => l10n.videoPresentationFailed,
    MessageKey.sourceSyncHistoryLimit => l10n.sourceSyncHistoryLimit,
    MessageKey.mobileAudioFocusDenied => l10n.mobileAudioFocusDenied,
    MessageKey.mobileAudioFailed => l10n.mobileAudioFailed,
    MessageKey.sourceSyncUnavailable => l10n.sourceSyncUnavailable,
    MessageKey.sourceSyncIncomplete => l10n.sourceSyncIncomplete,
    MessageKey.sourceSyncConflict => l10n.sourceSyncConflict,
    MessageKey.favoriteLimit => l10n.favoriteLimit,
    MessageKey.cacheAudioInUse => l10n.cacheAudioInUse,
    MessageKey.cacheUnsafePath => l10n.cacheUnsafePath,
    MessageKey.backupRestoreFailed => l10n.backupRestoreFailed,
    MessageKey.backupInvalid => l10n.backupInvalid,
    MessageKey.backupTooLarge => l10n.backupTooLarge,
    MessageKey.backupRestorePending => l10n.backupRestorePending,
    MessageKey.backupCancelled => l10n.backupCancelled,
    MessageKey.backupFailed => l10n.backupFailed,
    MessageKey.backupSaved => l10n.backupSaved,
    MessageKey.backupStaged => l10n.backupStaged,
    MessageKey.backupPendingCancelled => l10n.backupPendingCancelled,
    MessageKey.backupRollbackMissing => l10n.backupRollbackMissing,
    MessageKey.followingAccountChanged => l10n.followingAccountChanged,
    MessageKey.albumMissing => l10n.albumMissing,
    MessageKey.albumEmpty => l10n.albumEmpty,
    MessageKey.chapterMissing => l10n.chapterMissing,
    MessageKey.resumeUnavailable => l10n.resumeUnavailable,
    MessageKey.nextChapterFailed => l10n.nextChapterFailed,
    MessageKey.historyMoreFailed => l10n.historyMoreFailed,
    MessageKey.historyUpdateFailed => l10n.historyUpdateFailed,
    MessageKey.untitledAlbum => l10n.untitledAlbum,
    MessageKey.localListening => l10n.localListening,
    MessageKey.demoAlbum => l10n.demoAlbum,
    MessageKey.operationFailed => l10n.operationFailed,
    MessageKey.providerUnavailable => l10n.providerUnavailable,
    MessageKey.albumLimit => l10n.albumLimit,
    MessageKey.likeAlbumProtected => l10n.likeAlbumProtected,
    MessageKey.likeBusy => l10n.likeBusy,
    MessageKey.chapterLimit => l10n.chapterLimit,
    MessageKey.sessionExpired => l10n.sessionExpired,
    MessageKey.sessionRestoreFailed => l10n.sessionRestoreFailed,
    MessageKey.scanQr => l10n.scanQr,
    MessageKey.qrCreateFailed => l10n.qrCreateFailed,
    MessageKey.signedInSecure => l10n.signedInSecure,
    MessageKey.qrScanned => l10n.qrScanned,
    MessageKey.qrExpired => l10n.qrExpired,
    MessageKey.loginFailed => l10n.loginFailed,
    MessageKey.loggedOut => l10n.loggedOut,
    MessageKey.offlineListLimit => l10n.offlineListLimit,
    MessageKey.offlineUnsupported => l10n.offlineUnsupported,
    MessageKey.downloadBusy => l10n.downloadBusy,
    MessageKey.unsupportedContainer => l10n.unsupportedContainer,
    MessageKey.fileChanged => l10n.fileChanged,
    MessageKey.saveAudioFailed => l10n.saveAudioFailed,
    MessageKey.downloadUnauthorized => l10n.downloadUnauthorized,
    MessageKey.waitForCopy => l10n.waitForCopy,
    MessageKey.riskControl => l10n.riskControl,
    MessageKey.networkFailed => l10n.networkFailed,
    MessageKey.unexpectedResponse => l10n.unexpectedResponse,
    MessageKey.loginRequired => l10n.loginRequired,
    MessageKey.itemUnavailable => l10n.itemUnavailable,
    MessageKey.restrictedContent => l10n.restrictedContent,
    MessageKey.riskRejected => l10n.riskRejected,
    MessageKey.requestRejected => l10n.requestRejected(
      '${value.arguments['code']}',
    ),
    MessageKey.missingData => l10n.missingData,
    MessageKey.verificationRequired => l10n.verificationRequired,
    MessageKey.signingUnavailable => l10n.signingUnavailable,
    MessageKey.signingChanged => l10n.signingChanged,
    MessageKey.invalidVideo => l10n.invalidVideo,
    MessageKey.searchLimit => l10n.searchLimit,
    MessageKey.noChapters => l10n.noChapters,
    MessageKey.pageMissing => l10n.pageMissing,
    MessageKey.invalidSource => l10n.invalidSource,
    MessageKey.unsupportedSource => l10n.unsupportedSource,
    MessageKey.invalidCollection => l10n.invalidCollection,
    MessageKey.invalidCreator => l10n.invalidCreator,
    MessageKey.collectionLimit => l10n.collectionLimit,
    MessageKey.collectionUnavailable => l10n.collectionUnavailable,
    MessageKey.importLimit => l10n.importLimit,
    MessageKey.noAudio => l10n.noAudio,
    MessageKey.unsafeMedia => l10n.unsafeMedia,
    MessageKey.unexpectedQr => l10n.unexpectedQr,
    MessageKey.noSessionCookies => l10n.noSessionCookies,
    MessageKey.unknownLogin => l10n.unknownLogin,
    MessageKey.integrityFailed => l10n.integrityFailed,
    MessageKey.containerMismatch => l10n.containerMismatch,
    MessageKey.localFileMissing => l10n.localFileMissing,
    MessageKey.unknownDemo => l10n.unknownDemo,
    MessageKey.metadataLimit => l10n.metadataLimit,
    MessageKey.waitForDownload => l10n.waitForDownload,
    MessageKey.recoveryBusy => l10n.recoveryBusy,
    MessageKey.remoteBusy => l10n.remoteBusy,
    MessageKey.invalidAuthorization => l10n.invalidAuthorization,
    MessageKey.resourceChanged => l10n.resourceChanged,
    MessageKey.transferInterrupted => l10n.transferInterrupted,
    MessageKey.serverRejected => l10n.serverRejected,
    MessageKey.encodedRange => l10n.encodedRange,
    MessageKey.invalidRange => l10n.invalidRange,
    MessageKey.resourceLengthChanged => l10n.resourceLengthChanged,
    MessageKey.responseTooLarge => l10n.responseTooLarge,
    MessageKey.transferIncomplete => l10n.transferIncomplete,
    MessageKey.noAudioDevice => l10n.noAudioDevice,
    MessageKey.decodeFailed => l10n.decodeFailed,
    MessageKey.progressSaveFailed => l10n.progressSaveFailed,
    MessageKey.playbackFailed => l10n.playbackFailed,
    MessageKey.playbackTimedOut => l10n.playbackTimedOut,
    MessageKey.historyLoadFailed => l10n.historyLoadFailed,
    MessageKey.historySaveFailed => l10n.historySaveFailed,
    MessageKey.historyClearFailed => l10n.historyClearFailed,
    MessageKey.settingsSaveFailed => l10n.settingsSaveFailed,
  };

  String sourceLabel(SourceKind kind) => switch (kind) {
    SourceKind.demo => l10n.sourceDemo,
    SourceKind.local => l10n.sourceLocal,
    SourceKind.bilibili => l10n.sourceBilibili,
  };

  String loginState(LoginState state) => switch (state) {
    LoginState.signedOut => l10n.signedOut,
    LoginState.waiting => l10n.waiting,
    LoginState.scanned => l10n.scanned,
    LoginState.signedIn => l10n.signedIn,
    LoginState.expired => l10n.expired,
    LoginState.error => l10n.error,
  };

  String trackTitle(Track track) =>
      track.title.isEmpty ? l10n.untitledVideo : track.title;
  String albumTitle(Album album) => album.isLike
      ? l10n.likeAlbum
      : album.title.isEmpty
      ? l10n.untitledAlbum
      : album.title;
  String trackAuthor(Track track) => track.author.isNotEmpty
      ? track.author
      : track.kind == SourceKind.local
      ? l10n.localAudio
      : sourceLabel(track.kind);
}
