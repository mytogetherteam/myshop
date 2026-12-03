import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:my_shop/app.dart';
import 'package:my_shop/features/call/data/shop_call_session.dart';
import 'package:my_shop/features/call/presentation/active_call_screen.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

class ShopFloatingCallBanner extends StatefulWidget {
  const ShopFloatingCallBanner({super.key});

  @override
  State<ShopFloatingCallBanner> createState() => _ShopFloatingCallBannerState();
}

class _ShopFloatingCallBannerState extends State<ShopFloatingCallBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  late final Animation<double> _pulseAnim;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.85, end: 1.1).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ShopCallSession();
    return ValueListenableBuilder<ShopCallState>(
      valueListenable: session.state,
      builder: (context, state, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: ActiveCallScreen.isVisibleNotifier,
          builder: (context, isVisible, _) {
            if (isVisible ||
                (state != ShopCallState.connected &&
                    state != ShopCallState.reconnecting)) {
              return const SizedBox.shrink();
            }

            final displayName = session.currentDisplayName ?? 'Ongoing Call';

            return Material(
              color: const Color(0xFF22C55E),
              child: InkWell(
                onTap: () {
                  final nav = App.navigatorKey.currentState;
                  if (nav == null || ActiveCallScreen.isVisibleNotifier.value) {
                    return;
                  }
                  nav.push(
                    MaterialPageRoute(
                      builder: (_) => ActiveCallScreen(
                        callerName: displayName,
                        callerImageUrl: session.currentDisplayImageUrl,
                      ),
                    ),
                  );
                },
                child: SafeArea(
                  bottom: false,
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        ScaleTransition(
                          scale: state == ShopCallState.connected
                              ? const AlwaysStoppedAnimation(1.0)
                              : _pulseAnim,
                          child: const Icon(
                            PhosphorIcons.phoneCallFill,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                displayName,
                                style: GoogleFonts.inter(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (state == ShopCallState.reconnecting)
                                Text(
                                  'Reconnecting...',
                                  style: GoogleFonts.inter(
                                    color: Colors.white.withValues(alpha: 0.9),
                                    fontSize: 11,
                                  ),
                                )
                              else
                                _ShopBannerTimer(),
                            ],
                          ),
                        ),
                        const Icon(
                          PhosphorIcons.caretRight,
                          color: Colors.white70,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _ShopBannerTimer extends StatefulWidget {
  @override
  State<_ShopBannerTimer> createState() => _ShopBannerTimerState();
}

class _ShopBannerTimerState extends State<_ShopBannerTimer> {
  late final Timer _timer;
  Duration _elapsed = Duration.zero;
  late final DateTime _startedAt;

  @override
  void initState() {
    super.initState();
    _startedAt = ShopCallSession().connectedAt ?? DateTime.now();
    _elapsed = DateTime.now().difference(_startedAt);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _elapsed = DateTime.now().difference(_startedAt));
      }
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mins = _elapsed.inMinutes.toString().padLeft(2, '0');
    final secs = (_elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return Text(
      'Tap to return • $mins:$secs',
      style: GoogleFonts.inter(
        color: Colors.white.withValues(alpha: 0.9),
        fontSize: 11,
      ),
    );
  }
}

