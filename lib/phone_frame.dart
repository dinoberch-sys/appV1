// iPhone 13 Pro Max-ийн хүрээ — апп-ыг утасны бодит хэмжээгээр харуулна.

import 'package:flutter/material.dart';

class PhoneFrame extends StatelessWidget {
  const PhoneFrame({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  // iPhone 13 Pro Max: 1284×2778 пиксел, @3x → 428×926 цэг
  static const Size screen = Size(428, 926);
  static const EdgeInsets safeArea = EdgeInsets.only(top: 47, bottom: 34);
  static const double bezel = 12;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final media = MediaQuery.of(context);
    final outer = Size(screen.width + bezel * 2, screen.height + bezel * 2);
    // Цонх жижиг бол хүрээг бүхэлд нь багтаахаар жижигрүүлнэ
    final scale = [
      1.0,
      (media.size.width - 24) / outer.width,
      (media.size.height - 24) / outer.height,
    ].reduce((a, b) => a < b ? a : b).clamp(0.2, 1.0);

    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFFE9EBEF),
        child: Center(
          child: Transform.scale(
            scale: scale,
            child: Container(
              width: outer.width,
              height: outer.height,
              padding: const EdgeInsets.all(bezel),
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C1E),
                borderRadius: BorderRadius.circular(64),
                border: Border.all(color: const Color(0xFF74777C), width: 1.5),
                boxShadow: const [
                  BoxShadow(blurRadius: 30, color: Color(0x33000000)),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(52),
                child: Stack(
                  children: [
                    MediaQuery(
                      data: media.copyWith(
                        size: screen,
                        padding: safeArea,
                        viewPadding: safeArea,
                        devicePixelRatio: 3,
                      ),
                      child: child,
                    ),
                    // Notch, earpiece, and front camera
                    Positioned(
                      top: 0,
                      left: (screen.width - 174) / 2,
                      child: IgnorePointer(
                        child: SizedBox(
                          width: 174,
                          height: 36,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Container(
                                  width: 58,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF24262A),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                                Positioned(
                                  left: 29,
                                  child: Container(
                                    width: 9,
                                    height: 9,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF101722),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: const Color(0xFF303B4A),
                                        width: 1,
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  right: 28,
                                  child: Container(
                                    width: 5,
                                    height: 5,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF18202A),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Home indicator
                    Positioned(
                      bottom: 8,
                      left: (screen.width - 134) / 2,
                      child: IgnorePointer(
                        child: Container(
                          width: 134,
                          height: 5,
                          decoration: BoxDecoration(
                            color: const Color(0x99000000),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
