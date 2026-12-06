// The Tickets button in the Tc top bar, for the Windows app and a player who plays with
// printed tickets. Until 2026-12-06 Print sat in this bar's right half; it is now BET, beside
// CLEAR in the bottom-right buttons (right_panel.dart, _DesktopButtonBlock). The right half is
// kept empty so Tickets keeps its size and place.
//
// Belongs to Tc only.

import 'package:flutter/material.dart';

import '../common/ticket_count_bubble.dart';
import '../../print_ticket/tc_print_controller.dart';

class TcPrintBar extends StatelessWidget {
  const TcPrintBar({super.key, required this.controller, required this.onTickets});

  final TcPrintController controller;
  final VoidCallback onTickets;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!controller.showButtons) return const SizedBox.shrink();
        return LayoutBuilder(
          builder: (context, box) {
            final font = box.maxHeight * 0.44;
            return Row(
              children: [
                Expanded(
                  child: Stack(
                    clipBehavior: Clip.none,
                    fit: StackFit.expand,
                    children: [
                      _TicketsButton(
                        key: const ValueKey('print-tickets'),
                        label: 'TICKETS',
                        fontSize: font,
                        colors: const [Color(0xFFB65CFF), Color(0xFF7B2FD6), Color(0xFF4F1596)],
                        onTap: onTickets,
                      ),
                      if (controller.tickets.isNotEmpty)
                        Positioned(
                          top: -font * 0.55,
                          right: -font * 0.3,
                          child: TicketCountBubble(count: controller.tickets.length, fontSize: font * 0.62),
                        ),
                    ],
                  ),
                ),
                SizedBox(width: box.maxWidth * 0.03),
                // Where Print was: left empty (see the note at the top).
                const Expanded(child: SizedBox.shrink()),
              ],
            );
          },
        );
      },
    );
  }
}

/// The TICKETS button: a rounded gradient key with its label. Always usable (it opens the Tickets
/// list), so it always reports itself enabled and shows the hand cursor. Named `_PrintButton` until
/// 2026-12-07, from when it also drew PRINT (BET since 2026-12-06, no longer in this bar).
class _TicketsButton extends StatelessWidget {
  const _TicketsButton({
    super.key,
    required this.label,
    required this.fontSize,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final double fontSize;
  final List<Color> colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: true,
      label: label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(fontSize * 0.5),
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors),
              border: Border.all(color: const Color(0x66FFFFFF)),
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: fontSize * 0.5),
                  child: Text(
                    label,
                    maxLines: 1,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontFamily: 'Oswald',
                      fontWeight: FontWeight.w700,
                      fontSize: fontSize,
                      letterSpacing: fontSize * 0.05,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
