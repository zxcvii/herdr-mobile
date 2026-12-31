import 'dart:io';

import 'package:herdr_mobile/data/services/phone_save.dart';

/// A file saver with no platform channel: records what it was asked to save,
/// and answers the way the phone would. [answer] is what the person did when the
/// picker opened (a folder picked, a cancel, a failure).
class FakeSaver implements FileSaver {
  /// Basenames of the copies it was handed, and the machine names it was given.
  final files = <String>[];
  final names = <String>[];

  SaveResult answer = (saved: true, problem: null, folder: 'Download');

  @override
  Future<SaveResult> saveToFolder(File file, {required String name}) async {
    files.add(file.uri.pathSegments.last);
    names.add(name);
    return answer;
  }
}
