import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../features/state/app_providers.dart';

void toast(BuildContext context, String message) => showFToast(context: context, title: Text(message));

/// Every contextual action in the app opens through this bottom sheet. It can
/// be dragged down, dismissed by tapping outside, or closed with Android back.
Future<T?> showAppSheet<T>(BuildContext context, WidgetBuilder builder, {double ratio = 0.9}) {
  final settings = ProviderScope.containerOf(context, listen: false).read(settingsProvider);
  return showFSheet<T>(
    context: context,
    side: FLayout.btt,
    mainAxisMaxRatio: ratio,
    useSafeArea: true,
    style: settings.animate('animSheets')
        ? const .context()
        : const FModalSheetStyleDelta.delta(
            motion: FModalSheetMotionDelta.delta(expandDuration: Duration.zero, collapseDuration: Duration.zero)),
    builder: builder,
  );
}

/// Rounded sheet surface with a drag handle, a title and scrolling content.
class SheetScaffold extends StatelessWidget {
  const SheetScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.children = const [],
    this.child,
    this.actions = const [],
    this.expand = false,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  /// Replaces the scrolling list, for sheets with their own layout.
  final Widget? child;
  final List<Widget> actions;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final body = child ??
        ListView(
          shrinkWrap: !expand,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          children: children,
        );
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: theme.colors.background,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border.all(color: theme.colors.border),
          ),
          child: Column(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 6),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: theme.colors.border, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: theme.typography.body.lg.copyWith(fontWeight: FontWeight.w600)),
                      if (subtitle != null) Muted(subtitle!),
                    ]),
                  ),
                  ...actions,
                ]),
              ),
              expand ? Expanded(child: body) : Flexible(child: body),
            ],
          ),
        ),
      ),
    );
  }
}

class Muted extends StatelessWidget {
  const Muted(this.text, {super.key, this.align});
  final String text;
  final TextAlign? align;
  @override
  Widget build(BuildContext context) => Text(text,
      textAlign: align, style: context.theme.typography.body.sm.copyWith(color: context.theme.colors.mutedForeground));
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(text.toUpperCase(),
            style: context.theme.typography.body.xs
                .copyWith(color: context.theme.colors.mutedForeground, fontWeight: FontWeight.w700, letterSpacing: .8)),
      );
}

class ActionTile extends StatelessWidget {
  const ActionTile(this.icon, this.label, this.onPress,
      {super.key, this.subtitle, this.destructive = false, this.selected = false, this.trailing});
  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback? onPress;
  final bool destructive;
  final bool selected;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final color = destructive ? theme.colors.destructive : theme.colors.foreground;
    return FTappable(
      onPress: onPress,
      selected: selected,
      child: Opacity(
        opacity: onPress == null ? 0.4 : 1,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
          decoration: BoxDecoration(
              color: selected ? theme.colors.secondary : null, borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            Icon(icon, size: 19, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.body.sm.copyWith(color: color, fontWeight: FontWeight.w500)),
                if (subtitle != null) Muted(subtitle!),
              ]),
            ),
            ?trailing,
          ]),
        ),
      ),
    );
  }
}

class IconBtn extends StatelessWidget {
  const IconBtn(this.icon, this.label, this.onPress, {super.key, this.variant});
  final IconData icon;
  final String label;
  final VoidCallback? onPress;
  final FButtonVariant? variant;
  @override
  Widget build(BuildContext context) => FButton.icon(
        variant: variant ?? .ghost,
        semanticsLabel: label,
        semanticsTooltip: label,
        onPress: onPress,
        child: Icon(icon),
      );
}

class SmallButton extends StatelessWidget {
  const SmallButton(this.label, this.onPress, {super.key, this.icon, this.variant});
  final String label;
  final IconData? icon;
  final VoidCallback? onPress;
  final FButtonVariant? variant;
  @override
  Widget build(BuildContext context) => FButton(
        variant: variant ?? .outline,
        size: .sm,
        mainAxisSize: .min,
        onPress: onPress,
        prefix: icon == null ? null : Icon(icon),
        child: Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
      );
}

/// Single-choice row of pill buttons.
class Pills<T> extends StatelessWidget {
  const Pills({super.key, required this.values, required this.selected, required this.onSelect, this.label, this.scroll = false});
  final List<T> values;
  final T selected;
  final ValueChanged<T> onSelect;
  final String Function(T)? label;
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    final pills = [
      for (final v in values)
        SmallButton(label?.call(v) ?? '$v', () => onSelect(v),
            variant: v == selected ? FButtonVariant.primary : FButtonVariant.outline),
    ];
    return scroll
        ? SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(spacing: 6, children: pills),
          )
        : Wrap(spacing: 6, runSpacing: 6, children: pills);
  }
}

class Field extends StatefulWidget {
  const Field({super.key, this.label, this.hint, this.initial = '', this.onChanged, this.lines = 1, this.obscure = false,
      this.controller, this.keyboard, this.autofocus = false});
  final String? label;
  final String? hint;
  final String initial;
  final ValueChanged<String>? onChanged;
  final int lines;
  final bool obscure;
  final bool autofocus;
  final TextEditingController? controller;
  final TextInputType? keyboard;

  @override
  State<Field> createState() => _FieldState();
}

class _FieldState extends State<Field> {
  late final TextEditingController _own = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: FTextField(
          control: .managed(
              controller: widget.controller ?? _own,
              onChange: widget.onChanged == null ? null : (v) => widget.onChanged!(v.text)),
          label: widget.label == null ? null : Text(widget.label!),
          hint: widget.hint,
          autofocus: widget.autofocus,
          obscureText: widget.obscure,
          autocorrect: !widget.obscure,
          enableSuggestions: !widget.obscure,
          keyboardType: widget.keyboard,
          minLines: widget.lines > 1 ? widget.lines : null,
          maxLines: widget.lines > 1 ? widget.lines + 4 : 1,
        ),
      );
}

class SwitchRow extends StatelessWidget {
  const SwitchRow(this.label, this.value, this.onChange, {super.key, this.description});
  final String label;
  final String? description;
  final bool value;
  final ValueChanged<bool> onChange;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: context.theme.typography.body.sm.copyWith(fontWeight: FontWeight.w500)),
              if (description != null) Muted(description!),
            ]),
          ),
          const SizedBox(width: 12),
          FSwitch(value: value, onChange: onChange, semanticsLabel: label),
        ]),
      );
}

class SettingSwitch extends ConsumerWidget {
  const SettingSwitch(this.name, this.label, {super.key, this.description});
  final String name;
  final String label;
  final String? description;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    return SwitchRow(label, s.flag(name), (v) => s.set(name, v), description: description);
  }
}

class SettingChoice extends ConsumerWidget {
  const SettingChoice(this.name, this.label, this.values, {super.key});
  final String name;
  final String label;
  final List<String> values;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: context.theme.typography.body.sm.copyWith(fontWeight: FontWeight.w500)),
        const SizedBox(height: 6),
        Pills<String>(values: values, selected: s.str(name), onSelect: (v) => s.set(name, v)),
      ]),
    );
  }
}

class SettingSlider extends ConsumerWidget {
  const SettingSlider(this.name, this.label, this.min, this.max,
      {super.key, this.step = 1, this.format});
  final String name;
  final String label;
  final double min;
  final double max;
  final double step;
  final String Function(double)? format;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final value = s.num_(name).clamp(min, max).toDouble();
    final shown = format?.call(value) ?? (step < 1 ? value.toStringAsFixed(2) : value.round().toString());
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(label, style: context.theme.typography.body.sm.copyWith(fontWeight: FontWeight.w500))),
          Muted(shown),
        ]),
        const SizedBox(height: 6),
        FSlider(
          control: .liftedContinuous(
            value: FSliderValue(max: (value - min) / (max - min)),
            stepPercentage: step / (max - min),
            onChange: (v) {
              final next = ((min + v.max * (max - min)) / step).round() * step;
              if ((next - value).abs() > step / 2) s.set(name, next.clamp(min, max).toDouble());
            },
          ),
          tooltipBuilder: (_, f) => Text(shown),
        ),
      ]),
    );
  }
}

/// A text preference that saves as you type.
class SettingText extends ConsumerWidget {
  const SettingText(this.name, this.label, {super.key, this.hint, this.lines = 1});
  final String name;
  final String label;
  final String? hint;
  final int lines;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.read(settingsProvider);
    return Field(label: label, hint: hint, lines: lines, initial: s.str(name), onChanged: (v) => s.set(name, v));
  }
}

Future<bool> confirmSheet(BuildContext context, String title, String message, String action) async =>
    await showAppSheet<bool>(
      context,
      (context) => SheetScaffold(title: title, children: [
        Text(message, style: context.theme.typography.body.sm),
        const SizedBox(height: 16),
        FButton(variant: .destructive, onPress: () => Navigator.pop(context, true), child: Text(action)),
        const SizedBox(height: 8),
        FButton(variant: .outline, onPress: () => Navigator.pop(context, false), child: const Text('Cancel')),
      ]),
    ) ??
    false;

Future<String?> promptSheet(BuildContext context, String title,
    {String initial = '', String? hint, int lines = 1, String action = 'Save'}) {
  var value = initial;
  return showAppSheet<String>(
    context,
    (context) => SheetScaffold(title: title, children: [
      Field(initial: initial, hint: hint, lines: lines, autofocus: true, onChanged: (v) => value = v),
      const SizedBox(height: 8),
      FButton(onPress: () => Navigator.pop(context, value), child: Text(action)),
    ]),
  );
}
