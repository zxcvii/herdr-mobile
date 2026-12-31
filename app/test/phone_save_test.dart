import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herdr_mobile/data/services/phone_save.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(AndroidFileSaver.channelName);

  late Directory root;
  late File staged;
  late List<MethodCall> calls;

  /// Answers the platform edge as [pick] and [write] answer it; a throw is that
  /// call failing with a `PlatformException`.
  void answer({Object? picked, Object? written = 'saved'}) {
    calls = [];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      final reply = call.method == 'pick' ? picked : written;
      if (reply is PlatformException) throw reply;
      return reply;
    });
    addTearDown(() => binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  }

  setUp(() {
    // The saver is Android's; a test host is not.
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    root = Directory.systemTemp.createTempSync('phone_save_test');
    staged = File('${root.path}/clip.mp4')..writeAsBytesSync([1, 2, 3, 4]);
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      root.deleteSync(recursive: true);
    });
  });

  test('a folder the person picks gets the copy, and the folder is named back', () async {
    answer(picked: {'uri': 'content://docs/document/primary%3ADownload%2Fclip.mp4', 'name': 'Download'});

    final result = await const AndroidFileSaver().saveToFolder(staged, name: 'clip.mp4');

    expect(result, (saved: true, problem: null, folder: 'Download'));
    expect(calls.map((c) => c.method), ['pick', 'write'], reason: 'ask first, then write');
    expect(calls.first.arguments, {'name': 'clip.mp4'}, reason: 'the picker fills in the machine name');
    expect(calls.last.arguments, {'path': staged.path, 'uri': 'content://docs/document/primary%3ADownload%2Fclip.mp4'});
  });

  test('a folder the phone cannot name is saved without one', () async {
    answer(picked: {'uri': 'content://docs/document/msf%3A42', 'name': null});

    final result = await const AndroidFileSaver().saveToFolder(staged, name: 'clip.mp4');

    expect(result, (saved: true, problem: null, folder: null), reason: 'the app says it saved, not where');
    expect(calls.map((c) => c.method), ['pick', 'write']);
  });

  test('closing the picker writes nothing and says nothing', () async {
    answer(picked: null);

    final result = await const AndroidFileSaver().saveToFolder(staged, name: 'clip.mp4');

    expect(result, (saved: false, problem: null, folder: null));
    expect(calls.map((c) => c.method), ['pick'], reason: 'no write without a destination');
  });

  test('a phone with no file manager says so', () async {
    answer(picked: PlatformException(code: 'noPicker'));

    final result = await const AndroidFileSaver().saveToFolder(staged, name: 'clip.mp4');

    expect(result.problem, 'This phone has no file manager to save into.');
    expect(calls.map((c) => c.method), ['pick'], reason: 'nothing was written after the refusal');
  });

  test('out of space keeps its own words', () async {
    answer(
      picked: {'uri': 'content://docs/document/x', 'name': 'x'},
      written: PlatformException(code: 'noSpace'),
    );

    final result = await const AndroidFileSaver().saveToFolder(staged, name: 'clip.mp4');

    expect(result, (saved: false, problem: 'The phone is out of space.', folder: null));
  });

  test('an unknown failure keeps the phone\u2019s own sentence', () async {
    answer(
      picked: {'uri': 'content://docs/document/x', 'name': 'x'},
      written: PlatformException(code: 'failed', message: 'The file couldn\u2019t be written to that folder.'),
    );

    final result = await const AndroidFileSaver().saveToFolder(staged, name: 'clip.mp4');

    expect(result.problem, 'The file couldn\u2019t be written to that folder.');
  });

  test('a write that answers anything but saved is not a save', () async {
    answer(picked: {'uri': 'content://docs/document/x', 'name': 'x'}, written: 'weird');

    final result = await const AndroidFileSaver().saveToFolder(staged, name: 'clip.mp4');

    expect(result.saved, isFalse);
    expect(result.problem, isNotEmpty);
  });

  test('an app without the channel says where it does work', () async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);

    final result = await const AndroidFileSaver().saveToFolder(staged, name: 'clip.mp4');

    expect(result, (saved: false, problem: 'Saving to a folder works on Android only.', folder: null));
  });

  test('another phone\u2019s platform says the same', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    answer(picked: {'uri': 'x', 'name': 'x'});

    final result = await const AndroidFileSaver().saveToFolder(staged, name: 'clip.mp4');

    expect(result, (saved: false, problem: 'Saving to a folder works on Android only.', folder: null));
    expect(calls, isEmpty, reason: 'no channel call off Android');
  });
}
