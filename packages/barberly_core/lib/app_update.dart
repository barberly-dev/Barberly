import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

const int _maxApkBytes = 180 * 1024 * 1024;

const Map<String, String> _publicManifestUrls = {
  'barber':
      'https://raw.githubusercontent.com/barberly-dev/BARBERLY-Updates/main/barber.json',
  'customer':
      'https://raw.githubusercontent.com/barberly-dev/BARBERLY-Updates/main/customer.json',
  'owner':
      'https://raw.githubusercontent.com/barberly-dev/BARBERLY-Updates/main/owner.json',
};

/// Compares numeric semantic versions such as 1.4.2 and 1.10.0.
int compareBarberlyVersions(String left, String right) {
  List<int> parts(String value) {
    final normalized = value.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final core = normalized.split(RegExp(r'[-+]')).first;
    final values = core.split('.');
    if (values.length != 3 || values.any((part) => int.tryParse(part) == null)) {
      throw FormatException('Invalid semantic version: $value');
    }
    return values.map(int.parse).toList(growable: false);
  }

  final a = parts(left);
  final b = parts(right);
  for (var i = 0; i < 3; i++) {
    final result = a[i].compareTo(b[i]);
    if (result != 0) return result;
  }
  return 0;
}

class BarberlyUpdateManifest {
  const BarberlyUpdateManifest({
    required this.appId,
    required this.applicationId,
    required this.version,
    required this.buildNumber,
    required this.minimumSupportedBuildNumber,
    required this.downloadUrl,
    required this.sha256,
    required this.releaseNotes,
  });

  final String appId;
  final String applicationId;
  final String version;
  final int buildNumber;
  final int minimumSupportedBuildNumber;
  final Uri downloadUrl;
  final String sha256;
  final String releaseNotes;

  bool isMandatoryFor(int installedBuildNumber) =>
      installedBuildNumber < minimumSupportedBuildNumber;

  factory BarberlyUpdateManifest.fromMap(
    String appId,
    Map<String, dynamic> data,
  ) {
    final applicationId = data['applicationId'] as String?;
    final version = data['version'] as String?;
    final buildNumber = (data['buildNumber'] as num?)?.toInt();
    final minimumBuild =
        (data['minimumSupportedBuildNumber'] as num?)?.toInt() ?? 0;
    final rawUrl = data['downloadUrl'] as String?;
    final rawHash = data['sha256'] as String?;
    final notes =
        data['releaseNotes'] as String? ?? 'تحسينات عامة وإصلاحات للأخطاء.';

    if (appId != 'barber' && appId != 'customer' && appId != 'owner') {
      throw const FormatException('Unknown BARBERLY application.');
    }
    if (applicationId == null ||
        applicationId.isEmpty ||
        version == null ||
        buildNumber == null ||
        buildNumber < 1 ||
        minimumBuild < 0 ||
        rawUrl == null ||
        rawHash == null) {
      throw const FormatException('Update information is incomplete.');
    }

    compareBarberlyVersions(version, '0.0.0');
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const FormatException('The update download URL must use HTTPS.');
    }
    final normalizedHash = rawHash.toLowerCase().trim();
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(normalizedHash)) {
      throw const FormatException('The update SHA-256 checksum is invalid.');
    }

    return BarberlyUpdateManifest(
      appId: appId,
      applicationId: applicationId,
      version: version,
      buildNumber: buildNumber,
      minimumSupportedBuildNumber: minimumBuild,
      downloadUrl: uri,
      sha256: normalizedHash,
      releaseNotes: notes,
    );
  }
}

class BarberlyUpdateCheck {
  const BarberlyUpdateCheck({
    required this.currentVersion,
    required this.currentBuildNumber,
    required this.configured,
    this.update,
  });

  final String currentVersion;
  final int currentBuildNumber;
  final bool configured;
  final BarberlyUpdateManifest? update;

  bool get hasUpdate => update != null;
}

class BarberlyUpdateService {
  const BarberlyUpdateService();

  Future<BarberlyUpdateCheck> check(String appId) async {
    final manifestUrl = _publicManifestUrls[appId];
    if (manifestUrl == null) {
      throw ArgumentError.value(appId, 'appId', 'Unknown BARBERLY app.');
    }

    final package = await PackageInfo.fromPlatform();
    final build = int.tryParse(package.buildNumber) ?? 0;
    final manifestUri = Uri.parse(manifestUrl);
    // Bypass stale CDN/proxy copies so a newly published release is visible
    // immediately when the user taps Check for updates.
    final uri = manifestUri.replace(queryParameters: {
      ...manifestUri.queryParameters,
      'cacheBust': DateTime.now().microsecondsSinceEpoch.toString(),
    });
    final response = await http
        .get(
          uri,
          headers: const {
            'Accept': 'application/json',
            'Cache-Control': 'no-cache',
            'Pragma': 'no-cache',
          },
        )
        .timeout(const Duration(seconds: 25));

    if (response.statusCode == HttpStatus.notFound) {
      return BarberlyUpdateCheck(
        currentVersion: package.version,
        currentBuildNumber: build,
        configured: false,
      );
    }
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'تعذر قراءة قناة التحديث (HTTP ${response.statusCode}).',
        uri: uri,
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const FormatException('Update manifest must be a JSON object.');
    }
    final data = Map<String, dynamic>.from(decoded);
    if (data['enabled'] == false) {
      return BarberlyUpdateCheck(
        currentVersion: package.version,
        currentBuildNumber: build,
        configured: false,
      );
    }
    if (data['enabled'] != true) {
      throw const FormatException('Update manifest enabled flag is missing.');
    }

    final manifest = BarberlyUpdateManifest.fromMap(appId, data);
    if (manifest.applicationId != package.packageName) {
      throw const FormatException(
        'The published update belongs to a different BARBERLY application.',
      );
    }
    if (manifest.minimumSupportedBuildNumber > manifest.buildNumber) {
      throw const FormatException(
        'The minimum supported build cannot exceed the release build.',
      );
    }
    if (manifest.buildNumber <= build ||
        compareBarberlyVersions(manifest.version, package.version) <= 0) {
      return BarberlyUpdateCheck(
        currentVersion: package.version,
        currentBuildNumber: build,
        configured: true,
      );
    }

    return BarberlyUpdateCheck(
      currentVersion: package.version,
      currentBuildNumber: build,
      configured: true,
      update: manifest,
    );
  }

  Future<void> downloadAndInstall(
    BarberlyUpdateManifest manifest, {
    required void Function(int received, int? total) onProgress,
  }) async {
    final client = http.Client();
    final request = http.Request('GET', manifest.downloadUrl)
      ..followRedirects = true
      ..maxRedirects = 5;

    File? apkFile;
    try {
      final response = await client.send(request).timeout(
        const Duration(seconds: 45),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'تعذر تنزيل التحديث (HTTP ${response.statusCode}).',
        );
      }
      final total = response.contentLength;
      if (total != null && total > _maxApkBytes) {
        throw const HttpException('حجم ملف التحديث أكبر من الحد المسموح.');
      }

      final directory = await getTemporaryDirectory();
      apkFile = File(
        '${directory.path}/barberly-${manifest.appId}-${manifest.buildNumber}.apk',
      );
      if (await apkFile.exists()) await apkFile.delete();

      var received = 0;
      final sink = apkFile.openWrite();
      try {
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 45),
        )) {
          received += chunk.length;
          if (received > _maxApkBytes) {
            throw const HttpException('تجاوز ملف التحديث الحد المسموح.');
          }
          sink.add(chunk);
          onProgress(received, total);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (received == 0) {
        throw const HttpException('ملف التحديث فارغ.');
      }
      if (total != null && received != total) {
        throw const HttpException('لم يكتمل تنزيل ملف التحديث.');
      }

      final digest = await sha256.bind(apkFile.openRead()).first;
      if (digest.toString().toLowerCase() != manifest.sha256) {
        await apkFile.delete();
        throw const FormatException(
          'فشل التحقق من سلامة ملف التحديث. لم يتم فتحه للتثبيت.',
        );
      }

      final result = await OpenFilex.open(
        apkFile.path,
        type: 'application/vnd.android.package-archive',
      );
      if (result.type != ResultType.done) {
        throw StateError(result.message);
      }
    } catch (_) {
      if (apkFile != null) {
        try {
          if (await apkFile.exists()) await apkFile.delete();
        } catch (_) {
          // Keep the original network or validation error.
        }
      }
      rethrow;
    } finally {
      client.close();
    }
  }
}

class BarberlyUpdateCard extends StatefulWidget {
  const BarberlyUpdateCard({super.key, required this.appId});

  final String appId;

  @override
  State<BarberlyUpdateCard> createState() => _BarberlyUpdateCardState();
}

class _BarberlyUpdateCardState extends State<BarberlyUpdateCard> {
  final _service = const BarberlyUpdateService();
  BarberlyUpdateCheck? _check;
  bool _checking = false;
  bool _installing = false;
  double? _progress;
  String? _message;
  bool _messageIsError = false;

  @override
  void initState() {
    super.initState();
    _checkForUpdates();
  }

  Future<void> _checkForUpdates() async {
    if (_checking || _installing) return;
    setState(() {
      _checking = true;
      _message = null;
      _messageIsError = false;
    });
    try {
      final result = await _service.check(widget.appId);
      if (!mounted) return;
      setState(() {
        _check = result;
        _message = result.hasUpdate
            ? 'كاين إصدار جديد جاهز ليك.'
            : result.configured
                ? 'راك تستعمل آخر إصدار متاح.'
                : 'لا يوجد تحديث منشور على الخادم حالياً.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = _friendlyUpdateError(error);
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _downloadUpdate() async {
    final manifest = _check?.update;
    if (manifest == null || _installing) return;
    setState(() {
      _installing = true;
      _progress = 0;
      _message = 'جاري تنزيل التحديث بأمان...';
      _messageIsError = false;
    });
    try {
      await _service.downloadAndInstall(
        manifest,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _progress = total == null || total <= 0
                ? null
                : (received / total).clamp(0.0, 1.0);
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _message = 'اكتمل التنزيل. أكّد التثبيت في شاشة Android التي ظهرت.';
        _progress = 1;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = _friendlyUpdateError(error);
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final update = _check?.update;
    final mandatory =
        update?.isMandatoryFor(_check?.currentBuildNumber ?? 0) ?? false;
    final appLabel =
        widget.appId == 'barber' ? 'تطبيق الحلاق' : widget.appId == 'owner' ? 'تطبيق المالك' : 'تطبيق الزبون';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [Color(0xFFFFFCF5), Colors.white],
          ),
          border: Border.all(
              color: const Color(0xFFD7B36A).withValues(alpha: 0.55)),
          borderRadius: BorderRadius.circular(20),
        ),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFF3E7CE),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.system_update_alt_rounded,
                    color: Color(0xFF805D22)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'تحديثات BARBERLY',
                      style: TextStyle(
                          color: Color(0xFF171717),
                          fontWeight: FontWeight.w900,
                          fontSize: 16),
                    ),
                    Text(
                      appLabel,
                      style: const TextStyle(
                          color: Color(0xFF77736B), fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (update != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE7F5EB),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Text(
                    mandatory ? 'مهم' : 'جديد',
                    style: const TextStyle(
                        color: Color(0xFF246B3B),
                        fontSize: 10,
                        fontWeight: FontWeight.w800),
                  ),
                ),
            ]),
            const SizedBox(height: 14),
            if (update != null) ...[
              Text(
                'الإصدار ${update.version}  •  بناء ${update.buildNumber}',
                style: const TextStyle(
                    color: Color(0xFF171717), fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                update.releaseNotes,
                style: const TextStyle(
                    color: Color(0xFF77736B), fontSize: 12, height: 1.5),
              ),
              const SizedBox(height: 12),
            ] else
              Text(
                _check == null
                    ? 'تحقق من أحدث نسخة واحصل على التحسينات أولاً بأول.'
                    : 'الإصدار المثبت: ${_check!.currentVersion} (${_check!.currentBuildNumber})',
                style: const TextStyle(
                    color: Color(0xFF77736B), fontSize: 12, height: 1.5),
              ),
            if (_installing) ...[
              LinearProgressIndicator(value: _progress),
              const SizedBox(height: 7),
              Text(
                _progress == null
                    ? 'جاري التحميل...'
                    : 'تم تنزيل ${(_progress! * 100).round()}%',
                style: const TextStyle(
                    color: Color(0xFF77736B), fontSize: 11),
              ),
              const SizedBox(height: 10),
            ],
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  _message!,
                  style: TextStyle(
                    color: _messageIsError
                        ? const Color(0xFFB42318)
                        : const Color(0xFF6B5A3A),
                    fontSize: 11,
                    height: 1.4,
                  ),
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: (_checking || _installing)
                    ? null
                    : update != null
                        ? _downloadUpdate
                        : _checkForUpdates,
                icon: _checking || _installing
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(update != null
                        ? Icons.download_rounded
                        : Icons.refresh_rounded),
                label: Text(
                  _checking
                      ? 'جاري التحقق...'
                      : _installing
                          ? 'جاري التحميل...'
                          : update != null
                              ? mandatory
                                  ? 'تثبيت التحديث الضروري'
                                  : 'تحميل وتثبيت التحديث'
                              : 'التحقق من التحديثات',
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF171717),
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'سيطلب Android تأكيد التثبيت لحماية جهازك. لا تتم أي عملية تثبيت صامتة.',
              style: TextStyle(
                  color: Color(0xFF8A857C), fontSize: 10, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

String _friendlyUpdateError(Object error) {
  if (error is SocketException ||
      error is HttpException ||
      error is http.ClientException ||
      error is TimeoutException) {
    return 'تعذر الاتصال أو تنزيل التحديث. تحقق من الإنترنت وحاول مجدداً.';
  }
  if (error is FormatException) {
    return 'بيانات التحديث غير سليمة؛ تم إيقاف العملية لحماية التطبيق.';
  }
  return error.toString().replaceFirst('Exception: ', '');
}
