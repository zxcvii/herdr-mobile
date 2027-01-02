import 'package:flutter/widgets.dart';

import '../../../data/models/places.dart';
import '../../../data/repositories/machine_connection.dart';
import '../../../data/repositories/session_launcher.dart';
import '../../../data/services/herdr_api.dart';
import '../../../data/words/error_words.dart';

import 'package:herdr_mobile/ui/core/kit.dart';

/// Null when [folder] is something herdr can open: an absolute path, `~`, or
/// `~/...`. No control characters: `~` paths are typed into a shell.
String? folderError(String? folder) {
  final v = folder?.trim() ?? '';
  if (v.isEmpty) return 'Choose a folder';
  if (controlChars.hasMatch(v)) return 'No line breaks or control characters';
  if (!v.startsWith('/') && !isHomeFolder(v)) return 'Start with / or ~';
  return null;
}

class NewSessionError {
  const NewSessionError(this.title, this.message);

  final String title;
  final String message;
}

/// Where a launch went wrong, in words for the person.
NewSessionError describeLaunchFailure(Object error, MachineConnection machine, String folder) {
  final name = machine.profile.label;
  return switch (error) {
    HerdrUnsupportedException() => NewSessionError(
      'Not supported by this ${machine.profile.backend.label}',
      unsupportedOn(
        machine.profile.backend,
        'workspace creation with environment variables',
        herdr:
            'herdr${machine.snapshot.version.isEmpty ? '' : ' ${machine.snapshot.version}'} on $name '
            'can’t create workspaces from here. Update herdr on that machine to start sessions from your phone.',
      ),
    ),
    FolderNotFoundException() => NewSessionError(
      'Folder not found',
      '$folder doesn’t exist on $name. Pick a folder that does.',
    ),
    _ => NewSessionError('Couldn’t start the session', describeError(error, machine: name)),
  };
}

/// What a start that stays on the board says: what started, where, with a way
/// to open it. It replaces a toast still showing from the start before, so
/// launching several in a row never queues them.
void showStartedToast(Toaster toaster, {required String message, required VoidCallback onOpen}) =>
    toaster.show(message, kind: ToastKind.success, action: ToastAction('Open', onOpen));
