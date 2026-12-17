import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/utilities/files.dart';
import '../../features/image_generation/generated_image.dart';
import '../../features/state/app_providers.dart';
import '../../models/chat.dart';
import '../../widgets/common.dart';
import 'chat_actions.dart';

Future<bool> _load(BuildContext context, Attachment a) async {
  await appOf(context).read(chatProvider).loadBytes(a);
  if (a.bytes != null) return true;
  if (context.mounted) toast(context, 'This image is no longer stored on this device.');
  return false;
}

Future<void> saveImage(BuildContext context, Attachment a) async {
  if (!await _load(context, a)) return;
  final saved = await saveBytes(safeFileName(a.name), a.bytes!);
  if (saved && context.mounted) toast(context, 'Image saved');
}

Future<void> shareImage(BuildContext context, Attachment a) async {
  if (!await _load(context, a)) return;
  try {
    await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(a.bytes!, mimeType: a.mime, name: a.name)],
      fileNameOverrides: [safeFileName(a.name)],
    ));
  } catch (_) {
    if (context.mounted) toast(context, 'Sharing is not available here. Use Save image.');
  }
}

/// Puts a copy of the image in the composer, so the next prompt can change it.
Future<void> reuseImage(BuildContext context, Attachment a) async {
  final added = await appOf(context).read(chatProvider).attachAgain(a);
  if (context.mounted) {
    toast(context, added ? 'Attached. Describe the change.' : 'This image is no longer stored on this device.');
  }
}

Future<void> showImageShapeSheet(BuildContext context) => showAppSheet<void>(
      context,
      (_) => Consumer(
        builder: (sheet, ref, _) {
          final settings = ref.watch(settingsProvider);
          return SheetScaffold(
            title: 'Image shape',
            subtitle: 'An image request sends only your latest message and its attachments.',
            children: [
              for (final shape in imageShapes)
                ActionTile(
                  switch (shape) {
                    'Square' => FLucideIcons.square,
                    'Landscape' => FLucideIcons.rectangleHorizontal,
                    'Portrait' => FLucideIcons.rectangleVertical,
                    _ => FLucideIcons.sparkles,
                  },
                  shape,
                  () {
                    settings.set('imageShape', shape);
                    Navigator.pop(sheet);
                  },
                  subtitle: aspectRatioFor(shape) ?? 'Let the model decide',
                  selected: settings.str('imageShape') == shape,
                ),
            ],
          );
        },
      ),
    );
