import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';

/// A static house ad for the "Nuggget" app, shown alongside the AdMob banners.
/// Styled after Nuggget's welcome screen: sky blue, the risograph wordmark and
/// little dino nuggets popping up over the button.
class NuggetPromoBanner extends StatefulWidget {
  const NuggetPromoBanner({super.key});

  @override
  State<NuggetPromoBanner> createState() => _NuggetPromoBannerState();
}

class _NuggetPromoBannerState extends State<NuggetPromoBanner>
    with SingleTickerProviderStateMixin {
  static const String _nuggetUrl = 'https://nuggget.app/';

  static const Color _sky = Color(0xFF6FB3EC);
  static const Color _navy = Color(0xFF0B3552);
  static const Color _cream = Color(0xFFFFFBF5);
  static const Color _red = Color(0xFFE5484D);
  static const Color _amber = Color(0xFFF5A623);

  static const double _height = 62;
  static const double _buttonH = 26;
  static const double _buttonW = 78;
  static const double _bottomGap = 9;
  static const double _dinoW = 30;
  static const List<String> _dinos = ['trex', 'bronto', 'parosaur'];

  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4800),
  )..repeat();

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final uri = Uri.parse(_nuggetUrl);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  /// 0 = hidden, 1 = fully up. Each dino takes a third of the loop.
  double _rise(int slot, double t) {
    final local = ((t * _dinos.length) - slot) % _dinos.length;
    if (local < 0 || local > 1) return 0;
    return math.sin(local * math.pi).clamp(0.0, 1.0) * 1.0;
  }

  Widget _wordmark() {
    Widget layer(Color fill, Offset o, {Color? stroke, double sw = 0}) {
      final base = const TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w900,
        letterSpacing: -0.6,
        height: 1.0,
      );
      return Transform.translate(
        offset: o,
        child: Stack(
          children: [
            if (stroke != null)
              Text('Nuggget',
                  style: base.copyWith(
                    foreground: Paint()
                      ..style = PaintingStyle.stroke
                      ..strokeWidth = sw
                      ..strokeJoin = StrokeJoin.round
                      ..color = stroke,
                  )),
            Text('Nuggget', style: base.copyWith(color: fill)),
          ],
        ),
      );
    }

    return Transform.rotate(
      angle: -3 * math.pi / 180,
      child: Stack(
        children: [
          layer(_navy, const Offset(3, 3), stroke: _navy, sw: 3),
          layer(_red, const Offset(1.5, 1.5), stroke: _navy, sw: 3),
          layer(_cream, Offset.zero, stroke: _navy, sw: 3),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const clipH = _height - _bottomGap - _buttonH;
    const maxRise = 22.0;
    return GestureDetector(
      onTap: _open,
      child: Container(
        height: _height,
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: _sky,
          borderRadius: BorderRadius.circular(8),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned(
              left: 12,
              top: 0,
              bottom: 0,
              right: _buttonW + 24,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _wordmark(),
                  const SizedBox(height: 5),
                  const Text(
                    'One Ask. One Tap. Done.',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _navy,
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            // Dinos rise from behind the top edge of the button.
            Positioned(
              right: 12,
              top: 0,
              width: _buttonW,
              height: clipH,
              child: ClipRect(
                child: AnimatedBuilder(
                  animation: _loop,
                  builder: (context, _) => Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      for (var i = 0; i < _dinos.length; i++)
                        Positioned(
                          left: 4 + i * ((_buttonW - 8 - _dinoW) / 2),
                          top: clipH - maxRise * _rise(i, _loop.value),
                          child: SvgPicture.asset(
                            'assets/dinos/${_dinos[i]}.svg',
                            width: _dinoW,
                            height: _dinoW,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              right: 12,
              bottom: _bottomGap,
              width: _buttonW,
              height: _buttonH,
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _amber,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _navy, width: 1.5),
                  boxShadow: const [
                    BoxShadow(color: _navy, offset: Offset(0, 2)),
                  ],
                ),
                child: const Text(
                  'Get the app',
                  style: TextStyle(
                    color: _navy,
                    fontWeight: FontWeight.w900,
                    fontSize: 11,
                  ),
                ),
              ),
            ),
            const Positioned(
              left: 14,
              bottom: 3,
              child: Text(
                'Safe House Studio',
                style: TextStyle(
                  color: Color(0xFF325A7B),
                  fontSize: 7,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
