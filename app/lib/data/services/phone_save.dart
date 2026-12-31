import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// How a save into the phone's own storage ended: [saved] in [folder] (the
/// place the person picked), or a [problem] in words, or neither when they
/// closed the picker (nothing to say).
typedef SaveResult = ({bool saved, String? problem, String? folder});

/// Puts a file that is already on the phone into a folder the person picks in
/// Android's own document picker. A small interface, so the file viewer is
/// tested without a platform channel.
abstract interface class FileSaver {
  /// [file] is the copy on the phone; [name] is its name on the machine, which
  /// the picker fills in and the destination keeps. Never throws: what went
  /// wrong is a [SaveResult.problem].
  Future<SaveResult> saveToFolder(File file, {required String name});
}

/// Android, through `MainActivity` (`dev.herdrmobile/save`): `pick` opens
/// `ACTION_CREATE_DOCUMENT` (Downloads first, the file's name in the field), and
/// `write` copies the file into the place the person picked, off the UI thread.
class AndroidFileSaver implements FileSaver {
  const AndroidFileSaver();

  static const channelName = 'dev.herdrmobile/save';

  static const _channel = MethodChannel(channelName);

  @override
  Future<SaveResult> saveToFolder(File file, {required String name}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return (saved: false, problem: 'Saving to a folder works on Android only.', folder: null);
    }
    try {
      final picked = await _channel.invokeMapMethod<String, Object?>('pick', {'name': name});
      final destination = picked?['uri'] as String?;
      // The person closed the picker: nothing was written, and nothing is said.
      if (destination == null) return (saved: false, problem: null, folder: null);
      final answer = await _channel.invokeMethod<String>('write', {'path': file.path, 'uri': destination});
      if (answer != 'saved') {
        return (saved: false, problem: 'The file couldn’t be written to that folder.', folder: null);
      }
      return (saved: true, problem: null, folder: picked?['name'] as String?);
    } on PlatformException catch (e) {
      return (saved: false, problem: _wordsFor(e), folder: null);
    } on MissingPluginException {
      return (saved: false, problem: 'Saving to a folder works on Android only.', folder: null);
    }
  }

  /// What Android said, in words for the person. An unknown code keeps its
  /// message when it has one, so a new failure is never swallowed.
  static String _wordsFor(PlatformException e) => switch (e.code) {
    'noPicker' => 'This phone has no file manager to save into.',
    'noSpace' => 'The phone is out of space.',
    'busy' => 'A save is already asking for a folder.',
    _ => e.message ?? 'The file couldn’t be written to that folder.',
  };
}
