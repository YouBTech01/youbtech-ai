import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 40});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration:
            BoxDecoration(color: context.theme.colors.primary, borderRadius: BorderRadius.circular(size * .28)),
        child: Text('YB',
            textScaler: TextScaler.noScaling,
            style: context.theme.typography.body.md.copyWith(
                color: context.theme.colors.primaryForeground,
                fontSize: size * .38,
                fontWeight: FontWeight.w800,
                height: 1)),
      );
}
