import 'dart:io';
import '../../core/models.dart';
import 'download_record.dart';
import 'download_transport.dart';

/// Validate every candidate using the same grant, identity, and public-host policy.
class DownloadSourceAuthorization {
  const DownloadSourceAuthorization({required this.allowLoopbackHttp});
  final bool allowLoopbackHttp;
  Uri _authorizedUri(Track track, PlaybackSource source) {
    final uri = Uri.tryParse(source.uri);
    final stable = Uri.tryParse(track.source);
    final grant = source.downloadGrant;
    final fixture =
        uri != null &&
        allowLoopbackHttp &&
        uri.scheme == 'http' &&
        {'127.0.0.1', '::1'}.contains(uri.host);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.fragment.isNotEmpty ||
        !(fixture ||
            (uri.scheme == 'https' && (!uri.hasPort || uri.port == 443))) ||
        stable?.scheme == 'https' ||
        stable?.scheme == 'http' ||
        source.externalAudioUri != null ||
        grant == null ||
        grant.permission.trim().isEmpty ||
        (grant.bytes != null && grant.bytes! <= 0) ||
        (grant.sha256 != null &&
            !RegExp(r'^[a-f0-9]{64}$').hasMatch(grant.sha256!)) ||
        !audioExtensions.contains(grant.extension) ||
        (grant.representation != null &&
            !RegExp(
              r'^[A-Za-z0-9:._-]{1,200}$',
            ).hasMatch(grant.representation!)) ||
        (grant.sha256 == null &&
            (grant.extension != '.m4a' || grant.representation == null)) ||
        (track.kind == SourceKind.bilibili &&
            (grant.representation == null ||
                !RegExp(r'^BV[0-9A-Za-z]{10}$').hasMatch(track.source) ||
                track.cid == null ||
                track.cid! <= 0 ||
                (!fixture &&
                    !(uri.host.endsWith('.bilivideo.com') ||
                        uri.host.endsWith('.bilivideo.cn') ||
                        uri.host == 'upos-hz-mirrorakam.akamaized.net'))))) {
      throw const AppFailure.localized(MessageKey.invalidAuthorization);
    }
    final literal = InternetAddress.tryParse(uri.host);
    if (!fixture &&
        (uri.host == 'localhost' ||
            uri.host.endsWith('.localhost') ||
            (literal != null && !publicDownloadAddress(literal)))) {
      throw const AppFailure.localized(MessageKey.invalidAuthorization);
    }
    return uri;
  }

  List<Uri> candidates(Track track, PlaybackSource source) {
    final primary = _authorizedUri(track, source);
    final grant = source.downloadGrant!;
    if (grant.alternateUris.length > 7) {
      throw const AppFailure.localized(MessageKey.invalidAuthorization);
    }
    final sanitizedGrant = RemoteDownloadGrant(
      sha256: grant.sha256,
      bytes: grant.bytes,
      extension: grant.extension,
      permission: grant.permission,
      representation: grant.representation,
    );
    final candidates = <String, Uri>{};
    candidates[primary.toString()] = primary;
    for (final value in grant.alternateUris) {
      final candidate = PlaybackSource(
        value,
        headers: source.headers,
        downloadGrant: sanitizedGrant,
      );
      final uri = _authorizedUri(track, candidate);
      candidates.putIfAbsent(uri.toString(), () => uri);
    }
    return List.unmodifiable(candidates.values);
  }
}
