import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

String channelInitials(String name) => name
    .split(RegExp(r'\s+'))
    .where((word) => word.isNotEmpty)
    .take(2)
    .map((word) => word.characters.first)
    .join()
    .toUpperCase();

/// A channel's logo on a white card, sized by its parent's width.
///
/// iptvidn artwork is a 155×174 card with the channel name printed under the
/// logo; the card is cropped to the logo area so the name isn't shown twice.
/// Missing or broken logos fall back to the channel's initials.
class LogoCard extends StatelessWidget {
  const LogoCard({super.key, required this.logoUrl, required this.name});

  final String? logoUrl;
  final String name;

  static bool _isIptvidn(String url) =>
      Uri.tryParse(url)?.host.endsWith('iptvidn.com') ?? false;

  @override
  Widget build(BuildContext context) {
    final c = KivoColors.of(context);
    var hash = 0;
    for (final codeUnit in name.codeUnits) {
      hash = (hash * 31 + codeUnit) & 0x7fffffff;
    }
    final brightness = Theme.of(context).brightness;
    final paletteHue = HSLColor.fromColor(c.focus).hue;
    final hue = (paletteHue + hash % 360) % 360;
    final fallbackColor = HSLColor.fromAHSL(
      1,
      hue,
      .42,
      brightness == Brightness.dark ? .24 : .82,
    ).toColor();
    final foreground = brightness == Brightness.dark
        ? Colors.white
        : Colors.black;
    final fallback = ColoredBox(
      color: fallbackColor,
      child: Center(
        child: FittedBox(
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Text(
              channelInitials(name),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: foreground,
              ),
            ),
          ),
        ),
      ),
    );

    return AspectRatio(
      aspectRatio: AppSpacing.logoAspect,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppSpacing.radius),
        child: LayoutBuilder(
          builder: (context, box) {
            final url = logoUrl;
            if (url == null || url.isEmpty) return fallback;
            final w = box.maxWidth;
            final h = box.maxHeight;
            final dpr = MediaQuery.devicePixelRatioOf(context);
            Widget image(double width, BoxFit fit, Widget error) =>
                CachedNetworkImage(
                  imageUrl: url,
                  width: width,
                  fit: fit,
                  memCacheWidth: (width * dpr).ceil(),
                  placeholder: (_, _) => const SizedBox.shrink(),
                  errorWidget: (_, _, _) => error,
                );
            return ColoredBox(
              color: Colors.white,
              child: _isIptvidn(url)
                  ? Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        Positioned(
                          left: -w * .0576,
                          top: -h * .0684,
                          width: w * 1.115,
                          height: w * 1.115 * 174 / 155,
                          child: image(
                            w * 1.115,
                            BoxFit.fitWidth,
                            // Undo the crop offset so the fallback fills the card.
                            Padding(
                              padding: EdgeInsets.only(
                                left: w * .0576,
                                top: h * .0684,
                              ),
                              child: Align(
                                alignment: Alignment.topLeft,
                                child: SizedBox(
                                  width: w,
                                  height: h,
                                  child: fallback,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Padding(
                      padding: EdgeInsets.all(w * .06),
                      child: Center(
                        child: image(w * .88, BoxFit.contain, fallback),
                      ),
                    ),
            );
          },
        ),
      ),
    );
  }
}
