import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../domain/models/saved_clip.dart';

/// Reads details from saved files, and exchanges data with the share card.
class LibraryService {
  LibraryService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.reelvault/library');

  final MethodChannel _channel;
  final Map<String, Future<File?>> _covers = {};

  /// The clip's length in seconds, or null if its file cannot be read.
  Future<int?> readDuration(SavedClip clip) async {
    try {
      final milliseconds = await _describe(clip);
      return milliseconds == null ? null : (milliseconds / 1000).round();
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// A small picture from the clip, or null for sounds and unreadable files.
  ///
  /// Covers live in the cache folder, so Android can clear them when the phone
  /// runs low on space. They are made again when needed.
  Future<File?> cover(SavedClip clip) {
    if (clip.isAudio) return Future.value();
    return _covers[clip.id] ??= _loadCover(clip);
  }

  Future<File?> _loadCover(SavedClip clip) async {
    try {
      final file = await _coverFile(clip);
      if (!await file.exists()) await _describe(clip);
      return await file.exists() ? file : null;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> deleteCover(SavedClip clip) async {
    final cover = await _covers.remove(clip.id);
    if (cover != null && await cover.exists()) await cover.delete();
  }

  Future<int?> _describe(SavedClip clip) async {
    return _channel.invokeMethod<int>('describe', {
      'uri': clip.mediaUri,
      'coverPath': clip.isAudio ? null : (await _coverFile(clip)).path,
    });
  }

  Future<File> _coverFile(SavedClip clip) async {
    final cache = await getTemporaryDirectory();
    return File('${cache.path}/covers/${clip.id}.jpg');
  }

  /// Gives the share card what it needs to save links on its own.
  Future<void> configureQuickSave(Map<String, Object?> settings) async {
    try {
      await _channel.invokeMethod<void>('configureQuickSave', settings);
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  /// Clips saved from the share card that are not in the library yet.
  Future<List<SavedClip>> quickSaves() async {
    try {
      final raw = await _channel.invokeMethod<String>('quickSaves');
      final decoded = jsonDecode(raw ?? '[]') as List<dynamic>;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(SavedClip.fromJson)
          .toList();
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    } on FormatException {
      return const [];
    }
  }

  Future<void> removeQuickSaves(List<SavedClip> clips) {
    return _channel.invokeMethod<void>('removeQuickSaves', {
      'ids': [for (final clip in clips) clip.id],
    });
  }
}
