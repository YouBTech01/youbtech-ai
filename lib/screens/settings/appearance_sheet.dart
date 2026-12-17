import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../core/theme/app_theme.dart';
import '../../features/state/app_providers.dart';
import '../../features/state/settings_controller.dart';
import '../../widgets/common.dart';

const _appearanceKeys = [
  'themeMode', 'accent', 'accent2', 'customBg', 'customSurface', 'customText', 'customBorder', 'userBubble',
  'assistantStyle', 'radius', 'spacing', 'chatWidth', 'avatars', 'timestamps', 'modelLabel', 'separators',
  'fontFamily', 'fontScale', 'lineHeight', 'headingScale', 'codeFont', 'codeSize', 'fontWeight', 'compact',
  'sidebarWidth', 'sidebarRight', 'composerLines', 'messageAlign', 'splitView', 'animations', 'animMessage',
  'animTyping', 'animSidebar', 'animSheets', 'animPages', 'animSpeed', 'reduceMotion',
];

class AppearanceSheet extends ConsumerWidget {
  const AppearanceSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final custom = s.str('themeMode') == 'Custom';
    return SheetScaffold(title: 'Appearance', subtitle: 'Changes apply immediately.', expand: true, children: [
      const SettingChoice('themeMode', 'Theme', ['System', 'Light', 'Dark', 'OLED', 'Custom']),
      const _Swatches('accent', 'Accent color'),
      const _Swatches('accent2', 'Secondary accent (links)'),
      if (custom) ...[
        const SectionTitle('Custom colors'),
        const _ColorRow('customBg', 'Background'),
        const _ColorRow('customSurface', 'Surface'),
        const _ColorRow('customText', 'Text'),
        const _ColorRow('customBorder', 'Border'),
      ],
      const SectionTitle('Chat'),
      const _ColorRow('userBubble', 'User message background'),
      const SettingChoice('assistantStyle', 'Assistant messages', ['Plain', 'Card']),
      const SettingSlider('radius', 'Message corner radius', 0, 28),
      const SettingSlider('spacing', 'Message spacing', 4, 36),
      const SettingSlider('chatWidth', 'Chat maximum width', 520, 1200, step: 20),
      const SettingSwitch('avatars', 'Show avatar'),
      const SettingSwitch('timestamps', 'Show timestamps'),
      const SettingSwitch('modelLabel', 'Show model label'),
      const SettingSwitch('separators', 'Message separators'),
      const SectionTitle('Typography'),
      SettingChoice('fontFamily', 'Font', fontFamilies.keys.toList()),
      SettingSlider('fontScale', 'Font size', 0.8, 1.5, step: 0.05, format: (v) => '${(v * 100).round()}%'),
      const SettingSlider('lineHeight', 'Line height', 1.2, 2, step: 0.05),
      const SettingSlider('headingScale', 'Heading scale', 0.6, 1.6, step: 0.05),
      const SettingChoice('fontWeight', 'Message font weight', ['Light', 'Regular', 'Medium']),
      const SettingChoice('codeFont', 'Code font', ['monospace', 'serif', 'sans-serif']),
      const SettingSlider('codeSize', 'Code font size', 10, 20),
      const SectionTitle('Layout'),
      const SettingSwitch('compact', 'Compact density'),
      const SettingSlider('sidebarWidth', 'Sidebar width', 220, 420, step: 4),
      const SettingSwitch('sidebarRight', 'Sidebar on the right'),
      const SettingSlider('composerLines', 'Composer maximum lines', 2, 14),
      const SettingChoice('messageAlign', 'Message alignment', ['Split', 'Left']),
      const SettingSwitch('splitView', 'Side-by-side code workspace on wide screens'),
      const SectionTitle('Animations'),
      const SettingSwitch('animations', 'Enable animations'),
      const SettingSwitch('reduceMotion', 'Reduce motion'),
      const SettingSwitch('animMessage', 'Message entrance'),
      const SettingSwitch('animTyping', 'Typing indicator'),
      const SettingSwitch('animSidebar', 'Sidebar'),
      const SettingSwitch('animSheets', 'Bottom sheets'),
      const SettingSwitch('animPages', 'Page transitions'),
      SettingSlider('animSpeed', 'Animation speed', 0.5, 2, step: 0.25, format: (v) => '$v×'),
      const SizedBox(height: 12),
      FButton(variant: .outline, onPress: () => s.reset(_appearanceKeys), child: const Flexible(child: Text('Reset appearance to default', overflow: TextOverflow.ellipsis))),
    ]);
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color, this.label, this.selected, this.onPress);
  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onPress;
  @override
  Widget build(BuildContext context) => FTappable(
        semanticsLabel: label,
        onPress: onPress,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                  color: selected ? context.theme.colors.foreground : context.theme.colors.border, width: selected ? 3 : 1)),
          child: selected ? Icon(FLucideIcons.check, size: 16, color: onColor(color)) : null,
        ),
      );
}

class _Swatches extends ConsumerWidget {
  const _Swatches(this.name, this.label);
  final String name;
  final String label;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final value = s.integer(name);
    final customColor = value > 0xFFFFFF ? Color(value) : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: context.theme.typography.body.sm.copyWith(fontWeight: FontWeight.w500)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final (i, (title, color)) in accentPalette.indexed)
            _Dot(color ?? context.theme.colors.foreground, title, value == i, () => s.set(name, i)),
          if (customColor != null) _Dot(customColor, 'Custom', true, () => _pick(context, s, name)),
          SmallButton('Custom…', () => _pick(context, s, name), icon: FLucideIcons.pipette),
        ]),
      ]),
    );
  }
}

class _ColorRow extends ConsumerWidget {
  const _ColorRow(this.name, this.label);
  final String name;
  final String label;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final value = s.integer(name);
    return ActionTile(
      FLucideIcons.paintBucket,
      label,
      () => _pick(context, s, name),
      subtitle: value == 0 ? 'Default' : hexOf(Color(value)),
      trailing: value == 0
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 22, height: 22, decoration: BoxDecoration(color: Color(value), shape: BoxShape.circle,
                  border: Border.all(color: context.theme.colors.border))),
              IconBtn(FLucideIcons.rotateCcw, 'Reset $label', () => s.set(name, 0)),
            ]),
    );
  }
}

String hexOf(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

Color? parseHex(String text) {
  final clean = text.trim().replaceFirst('#', '');
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(clean)) return null;
  return Color(0xFF000000 | int.parse(clean, radix: 16));
}

Future<void> _pick(BuildContext context, SettingsController s, String name) async {
  final current = s.integer(name);
  final picked = await showAppSheet<Color>(
    context,
    (_) => _ColorPicker(current > 0xFFFFFF ? Color(current) : const Color(0xFF2563EB)),
  );
  if (picked != null) s.set(name, picked.toARGB32());
}

class _ColorPicker extends StatefulWidget {
  const _ColorPicker(this.initial);
  final Color initial;
  @override
  State<_ColorPicker> createState() => _ColorPickerState();
}

class _ColorPickerState extends State<_ColorPicker> {
  late HSVColor _color = HSVColor.fromColor(widget.initial);
  late final _hex = TextEditingController(text: hexOf(widget.initial));

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _set(HSVColor c) => setState(() {
        _color = c;
        _hex.text = hexOf(c.toColor());
      });

  Widget _slider(String label, double fraction, ValueChanged<double> onChange) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Muted(label),
          const SizedBox(height: 6),
          FSlider(
            control: .liftedContinuous(value: FSliderValue(max: fraction), onChange: (v) => onChange(v.max)),
            tooltipBuilder: (_, f) => Text('${(f * 100).round()}%'),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => SheetScaffold(title: 'Choose color', children: [
        Container(
            height: 56,
            decoration: BoxDecoration(
                color: _color.toColor(),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.theme.colors.border))),
        _slider('Hue', _color.hue / 360, (v) => _set(_color.withHue((v * 360).clamp(0, 359.9)))),
        _slider('Saturation', _color.saturation, (v) => _set(_color.withSaturation(v.clamp(0, 1)))),
        _slider('Brightness', _color.value, (v) => _set(_color.withValue(v.clamp(0, 1)))),
        Field(label: 'Hex', controller: _hex, onChanged: (text) {
          final c = parseHex(text);
          if (c != null && hexOf(_color.toColor()) != hexOf(c)) setState(() => _color = HSVColor.fromColor(c));
        }),
        const SizedBox(height: 8),
        FButton(onPress: () => Navigator.pop(context, _color.toColor()), child: const Text('Use this color')),
      ]);
}
