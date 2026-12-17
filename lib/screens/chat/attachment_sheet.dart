import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/utilities/documents.dart';
import '../../features/state/app_providers.dart';
import '../../models/chat.dart';
import '../../widgets/common.dart';
import 'chat_actions.dart';

const _kinds = <(String, IconData, String)>[
  ('photos', FLucideIcons.image, 'Photos'),
  ('camera', FLucideIcons.camera, 'Camera'),
  ('files', FLucideIcons.file, 'Files'),
  ('pdf', FLucideIcons.fileText, 'PDF'),
  ('docs', FLucideIcons.fileType, 'Documents (DOCX, TXT)'),
  ('code', FLucideIcons.fileCode, 'Code'),
  ('audio', FLucideIcons.music, 'Audio'),
  ('video', FLucideIcons.video, 'Video'),
  ('location', FLucideIcons.mapPin, 'Location'),
];

Future<void> showAttachmentSheet(BuildContext context) async {
  final choice = await showAppSheet<String>(
    context,
    (sheet) => SheetScaffold(title: 'Attach', subtitle: 'Support depends on the selected model.', children: [
      for (final (id, icon, label) in _kinds) ActionTile(icon, label, () => Navigator.pop(sheet, id)),
    ]),
  );
  if (choice == null || !context.mounted) return;
  final app = appOf(context);
  final chat = app.read(chatProvider);
  final compress = app.read(settingsProvider).flag('compressImages');
  final problems = <String>[];

  void add(String name, List<int> bytes) {
    try {
      chat.addAttachment(attachmentFromBytes(name, bytes));
    } on Exception catch (e) {
      problems.add(e is FormatException ? e.message : '$e');
    }
  }

  Future<void> files([List<String>? extensions, FileType type = FileType.custom]) async {
    final picked = await FilePicker.pickFiles(
        type: extensions == null ? type : FileType.custom, allowedExtensions: extensions);
    for (final f in picked) {
      if ((await f.length() ?? 0) > maxAttachmentBytes) {
        problems.add('"${f.name}" is too large.');
      } else {
        add(f.name, await f.readAsBytes());
      }
    }
  }

  try {
    switch (choice) {
      case 'photos':
        final images = await ImagePicker()
            .pickMultiImage(imageQuality: compress ? 80 : null, maxWidth: compress ? 2048 : null);
        for (final x in images) {
          add(x.name, await x.readAsBytes());
        }
      case 'camera':
        final x = await ImagePicker()
            .pickImage(source: ImageSource.camera, imageQuality: compress ? 80 : null, maxWidth: compress ? 2048 : null);
        if (x != null) add(x.name, await x.readAsBytes());
      case 'files':
        await files(null, FileType.any);
      case 'pdf':
        await files(['pdf']);
      case 'docs':
        await files(['docx', 'txt', 'md', 'csv']);
      case 'code':
        await files(['dart', 'py', 'js', 'ts', 'java', 'kt', 'php', 'html', 'css', 'json', 'xml', 'sql', 'yaml', 'sh']);
      case 'audio':
        await files(['wav', 'mp3', 'm4a', 'ogg', 'flac', 'aac']);
      case 'video':
        await files(['mp4', 'mov', 'webm']);
      case 'location':
        final text = await _location();
        chat.addAttachment(
            Attachment(name: 'Location', mime: 'text/plain', size: text.length, kind: AttachmentKind.location, text: text));
    }
  } catch (e) {
    problems.add('$e');
  }
  if (problems.isNotEmpty) chat.setNotice(problems.join(' '));
}

Future<String> _location() async {
  if (!await Geolocator.isLocationServiceEnabled()) throw 'Location services are turned off.';
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
  if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
    throw 'Location permission was not granted.';
  }
  final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(timeLimit: Duration(seconds: 20)));
  return 'My current location: latitude ${p.latitude.toStringAsFixed(5)}, longitude ${p.longitude.toStringAsFixed(5)}.';
}
