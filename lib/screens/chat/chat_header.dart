import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../core/routing/routes.dart';
import '../../features/state/app_providers.dart';
import '../../models/ai_model.dart';
import '../../widgets/common.dart';
import 'chat_actions.dart';
import 'model_selector_sheet.dart';

class PricingBadge extends StatelessWidget {
  const PricingBadge(this.model, {super.key});
  final AIModel model;
  @override
  Widget build(BuildContext context) {
    final (label, variant) = switch (model.pricingStatus) {
      'free' => ('Free', FBadgeVariant.primary),
      'paid' => ('Paid', FBadgeVariant.secondary),
      _ => ('Unknown', FBadgeVariant.outline),
    };
    return FBadge(variant: variant, child: Text(label));
  }
}

class ChatHeader extends ConsumerWidget {
  const ChatHeader({super.key, required this.onMenu});
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final providers = ref.watch(providersProvider);
    final chat = ref.watch(chatProvider);
    final model = providers.selected;
    final theme = context.theme;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: theme.colors.border))),
      child: Row(children: [
        IconBtn(FLucideIcons.panelLeft, 'Toggle sidebar', onMenu),
        const SizedBox(width: 4),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            FTappable(
              onPress: () => ref.read(workspaceProvider).show(null),
              child: Text(chat.current.meta.temporary ? 'You B Tech AI · Temporary' : 'You B Tech AI',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.md.copyWith(fontWeight: FontWeight.w700)),
            ),
            FTappable(
              semanticsLabel: 'Select model',
              onPress: () => chooseModel(context),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(
                  child: Text(
                      model == null
                          ? 'Select a model'
                          : '${model.name} · ${providers.config(model.providerId)?.name ?? model.providerId}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.sm.copyWith(color: theme.colors.mutedForeground)),
                ),
                const SizedBox(width: 4),
                Icon(FLucideIcons.chevronDown, size: 14, color: theme.colors.mutedForeground),
                if (model != null) ...[const SizedBox(width: 6), PricingBadge(model)],
              ]),
            ),
          ]),
        ),
        IconBtn(FLucideIcons.squarePen, 'New chat', () {
          ref.read(workspaceProvider).show(null);
          chat.newChat();
        }),
        IconBtn(FLucideIcons.settings, 'Settings', () => Navigator.pushNamed(context, Routes.settings)),
        IconBtn(FLucideIcons.ellipsisVertical, 'Conversation actions',
            () => showChatActions(context, chat.current.meta)),
      ]),
    );
  }
}
