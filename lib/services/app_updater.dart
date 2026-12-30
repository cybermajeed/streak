import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/utils/app_snackbar.dart';
import 'package:url_launcher/url_launcher.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.tagName,
    required this.notes,
    required this.releaseUrl,
    required this.assetName,
    required this.downloadUrl,
    required this.assetSize,
  });

  final String currentVersion;
  final String latestVersion;
  final String tagName;
  final String notes;
  final String releaseUrl;
  final String assetName;
  final String downloadUrl;
  final int assetSize;

  bool get hasUpdate => _compareSemver(latestVersion, currentVersion) > 0;
}

int _compareSemver(String a, String b) {
  List<int> parse(String v) {
    final clean = v.trim().replaceFirst(RegExp(r'^v'), '').split('+').first;
    final parts = clean.split('.');
    return [
      for (var i = 0; i < 3; i++)
        i < parts.length ? int.tryParse(parts[i]) ?? 0 : 0,
    ];
  }

  final pa = parse(a);
  final pb = parse(b);
  for (var i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
  }
  return 0;
}

class AppUpdater {
  const AppUpdater._();

  static const _channel = MethodChannel('streak/app_icon');
  static const _latestApi =
      'https://api.github.com/repos/cybermajeed/streak/releases/latest';
  static const _releasesPage = 'https://github.com/cybermajeed/streak/releases';

  static Future<String> _preferredAssetName() async {
    if (Platform.isWindows) return 'Streak-Setup.exe';
    if (Platform.isAndroid) {
      try {
        final abi = await _channel.invokeMethod<String>('deviceAbi') ?? '';
        if (abi.contains('armeabi-v7a')) return 'Streak-armeabi-v7a.apk';
        if (abi.contains('x86_64')) return 'Streak-x86_64.apk';
      } catch (_) {}
      return 'Streak-arm64-v8a.apk';
    }
    return '';
  }

  static Future<AppUpdateInfo> checkLatest() async {
    final info = await PackageInfo.fromPlatform();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(_latestApi));
      req.headers.set('User-Agent', 'StreakApp/${info.version}');
      req.headers.set('Accept', 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        throw HttpException('GitHub returned ${res.statusCode}');
      }
      final json = jsonDecode(body) as Map<String, dynamic>;
      final tag = (json['tag_name'] as String? ?? '').trim();
      final latest = tag.replaceFirst(RegExp(r'^v'), '');
      final notes = (json['body'] as String? ?? '').trim();
      final releaseUrl = (json['html_url'] as String?) ?? _releasesPage;

      final wanted = await _preferredAssetName();
      final assets = (json['assets'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();

      Map<String, dynamic>? match;
      for (final a in assets) {
        if (a['name'] == wanted) {
          match = a;
          break;
        }
      }

      return AppUpdateInfo(
        currentVersion: info.version,
        latestVersion: latest,
        tagName: tag,
        notes: notes,
        releaseUrl: releaseUrl,
        assetName: (match?['name'] as String?) ?? wanted,
        downloadUrl: (match?['browser_download_url'] as String?) ?? '',
        assetSize: (match?['size'] as int?) ?? 0,
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> promptAndUpdate(BuildContext context) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            SizedBox(width: 16),
            Expanded(child: Text('Checking for updates...')),
          ],
        ),
      ),
    );

    AppUpdateInfo update;
    try {
      update = await checkLatest();
    } catch (e) {
      if (!context.mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      await _showErrorPrompt(context, 'Could not check for updates: $e');
      return;
    }

    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();

    if (!update.hasUpdate) {
      AppSnackbar.success(
        context,
        'You are on the latest version (v${update.currentVersion})',
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Update available: ${update.tagName}'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 320),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Current: v${update.currentVersion}  →  New: v${update.latestVersion}',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: dialogContext.tokens.muted,
                  ),
                ),
                if (update.notes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(update.notes, style: const TextStyle(fontSize: 13.5)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              update.downloadUrl.isNotEmpty
                  ? 'Download & Install'
                  : 'Open Releases',
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    if (update.downloadUrl.isEmpty) {
      await launchUrl(
        Uri.parse(update.releaseUrl),
        mode: LaunchMode.externalApplication,
      );
      return;
    }

    await _downloadAndInstall(context, update);
  }

  static Future<void> _downloadAndInstall(
    BuildContext context,
    AppUpdateInfo update,
  ) async {
    final progress = ValueNotifier<double?>(0);
    final status = ValueNotifier<String>('Starting download...');
    var cancelled = false;
    HttpClient? client;

    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: Text('Downloading ${update.tagName}'),
          content: ValueListenableBuilder<double?>(
            valueListenable: progress,
            builder: (_, value, __) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: value),
                const SizedBox(height: 10),
                ValueListenableBuilder<String>(
                  valueListenable: status,
                  builder: (_, text, __) => Text(
                    text,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                cancelled = true;
                client?.close(force: true);
                Navigator.of(dialogContext).pop();
              },
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );

    try {
      final tempDir = await getTemporaryDirectory();
      final updateDir = Directory('${tempDir.path}${Platform.pathSeparator}streak_update');
      if (!updateDir.existsSync()) updateDir.createSync(recursive: true);
      final target = File('${updateDir.path}${Platform.pathSeparator}${update.assetName}');
      if (target.existsSync()) target.deleteSync();

      client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
      final req = await client.getUrl(Uri.parse(update.downloadUrl));
      req.headers.set('User-Agent', 'StreakApp/${update.currentVersion}');
      final res = await req.close();
      if (res.statusCode != 200) {
        throw HttpException('Download failed (${res.statusCode})');
      }

      final total = res.contentLength > 0 ? res.contentLength : update.assetSize;
      var received = 0;
      final sink = target.openWrite();
      try {
        await for (final chunk in res) {
          if (cancelled) return;
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            final ratio = (received / total).clamp(0.0, 1.0);
            progress.value = ratio;
            final mbDone = (received / (1024 * 1024)).toStringAsFixed(1);
            final mbTotal = (total / (1024 * 1024)).toStringAsFixed(1);
            status.value = '$mbDone MB / $mbTotal MB (${(ratio * 100).round()}%)';
          } else {
            progress.value = null;
            status.value = '${(received / (1024 * 1024)).toStringAsFixed(1)} MB';
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (cancelled || !context.mounted) return;
      Navigator.of(context, rootNavigator: true).pop();

      if (Platform.isAndroid) {
        final ok = await _channel.invokeMethod<bool>(
          'installApk',
          {'path': target.path},
        );
        if (ok != true && context.mounted) {
          AppSnackbar.error(context, 'Could not launch package installer.');
        }
      } else if (Platform.isWindows) {
        final runNow = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Ready to install'),
            content: const Text(
              'Streak will close to run the installer and reopen automatically once updated.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Later'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Install & Restart'),
              ),
            ],
          ),
        );
        if (runNow == true) {
          await Process.start(
            target.path,
            const ['/SILENT', '/CLOSEAPPLICATIONS', '/RESTARTAPPLICATIONS'],
            mode: ProcessStartMode.detached,
          );
          exit(0);
        }
      }
    } catch (e) {
      if (cancelled) return;
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        await _showErrorPrompt(context, 'Update failed: $e');
      }
    } finally {
      client?.close(force: true);
      progress.dispose();
      status.dispose();
    }
  }

  static Future<void> _showErrorPrompt(
    BuildContext context,
    String message,
  ) async {
    final openBrowser = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Update check'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Open GitHub'),
          ),
        ],
      ),
    );
    if (openBrowser == true) {
      await launchUrl(
        Uri.parse(_releasesPage),
        mode: LaunchMode.externalApplication,
      );
    }
  }
}
