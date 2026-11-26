import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/content_policy.dart';

bool get usesWindowsPlayer =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

/// Pass the stream URL as one argument to an installed player, without a shell.
Future<bool> openWindowsPlayer(String source) async {
  final uri = Uri.tryParse(source);
  if (!Platform.isWindows ||
      uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      source.contains('"') ||
      !ContentPolicy.allowsUrl(source)) {
    return false;
  }

  final environment = Platform.environment;
  final roots = <String>{
    if (environment['ProgramW6432'] case final String path) path,
    if (environment['ProgramFiles'] case final String path) path,
    if (environment['ProgramFiles(x86)'] case final String path) path,
    if (environment['LOCALAPPDATA'] case final String path) '$path\\Programs',
  }.where((path) => RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(path));
  const executables = [
    r'VideoLAN\VLC\vlc.exe',
    r'mpv\mpv.exe',
    r'MPC-HC\mpc-hc64.exe',
    r'MPC-HC\mpc-hc.exe',
    r'MPC-BE x64\mpc-be64.exe',
    r'MPC-BE\mpc-be.exe',
  ];
  for (final relative in executables) {
    for (final root in roots) {
      final executable = File('$root\\$relative');
      try {
        if (!await executable.exists()) continue;
        await Process.start(
          executable.path,
          [source],
          runInShell: false,
          mode: ProcessStartMode.detached,
        );
        return true;
      } on ProcessException {
        // Try the next installed player if Windows rejected the launch.
      } on FileSystemException {
        // An inaccessible installation is not usable.
      }
    }
  }
  return false;
}
