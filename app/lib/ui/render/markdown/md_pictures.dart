import 'package:flutter/widgets.dart';

import 'md_document.dart';

/// Draws one [MdPicture]: bytes in the message itself, a file on the machine,
/// or a chip when the source cannot be a picture. The owner decides, because
/// only a chat surface knows the session's machine and its folder; the renderer
/// never touches the host.
typedef MdPictureBuilder = Widget Function(BuildContext context, MdPicture picture);

/// What draws the pictures of a Markdown document below it, for every surface
/// that can show one. Without a scope, `MdBlockView` falls back to the text
/// renderer's chips: no fetching, the same quiet line as before.
class MdPictures extends InheritedWidget {
  const MdPictures({super.key, required this.build, required super.child});

  final MdPictureBuilder build;

  /// The nearest builder, or null when this surface shows chips.
  static MdPictures? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MdPictures>();

  @override
  bool updateShouldNotify(MdPictures oldWidget) => build != oldWidget.build;
}
