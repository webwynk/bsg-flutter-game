// BET: the print press for a player who plays with printed tickets, in the Windows app's desktop
// layout. It is the last button in the action bar's row, after DOUBLE (or REBET) and CLEAR
// (lucky16_controls_binding.dart). Until 2026-12-06 this was PRINT in the top bar
// (lucky16_print_bar.dart); only its name and place changed. A tap is Lucky16PrintController.press,
// exactly as before: printer check, then the server's charge, then the paper.
//
//   * PRINT's colours, in the shape of the buttons beside it (lucky16_action_buttons.dart):
//     green while there are chips to print and betting is open, grey otherwise, gold while printing.
//   * The word stays BET in every state. Never dimmed: grey already says "not now", and gold must
//     stay bright while a ticket prints.
//   * No click sound, as PRINT had none.
//
// Copied from lib/widgets/lucky_card/lucky_card_bet_button.dart (Lucky Card); only the names changed.
//
// Belongs to Lucky 16 Card only.

import 'package:flutter/widgets.dart';

import '../../print_ticket/lucky16_print_controller.dart';
import 'lucky16_action_buttons.dart';
import 'lucky16_layout.dart';
import 'lucky16_palette.dart';
import 'lucky16_stake_text.dart';

/// The word on the button.
const String kLucky16BetLabel = 'BET';

/// BET's colours for each look of the print controller: PRINT's green, gold and grey fills, with a
/// rim, an edge under it and a glow chosen like the other buttons' (lucky16_palette.dart).
Lucky16ButtonLook lucky16BetLook(Lucky16PrintLook look) => switch (look) {
      Lucky16PrintLook.ready => const Lucky16ButtonLook(
          fill: [Color(0xFF55FF55), Color(0xFF00AA00), Color(0xFF005500)],
          stops: [0.0, 0.45, 1.0],
          border: Color(0xFFC4FFC4),
          shadow: Color(0xFF003A00),
          glow: Color(0x7300CC00),
          textShadow: Color(0xFF003A00),
        ),
      Lucky16PrintLook.printing => const Lucky16ButtonLook(
          fill: [Color(0xFFFFE066), Color(0xFFD4AF37), Color(0xFF8B6914)],
          stops: [0.0, 0.45, 1.0],
          border: Color(0xFFFFF3A8),
          shadow: Color(0xFF5A3F00),
          glow: Color(0x80FFC400),
          textShadow: Color(0xFF5A3F00),
        ),
      Lucky16PrintLook.idle => const Lucky16ButtonLook(
          fill: [Color(0xFF8A8A8A), Color(0xFF5C5C5C), Color(0xFF3A3A3A)],
          stops: [0.0, 0.45, 1.0],
          border: Color(0xFFC8C8C8),
          shadow: Color(0xFF222222),
          glow: Color(0x00000000),
          textShadow: Color(0xFF222222),
        ),
    };

class Lucky16BetButton extends StatefulWidget {
  const Lucky16BetButton({super.key, required this.controller, required this.layout, required this.size});

  final Lucky16PrintController controller;
  final Lucky16Layout layout;

  /// The whole tappable area, in dp (its slot in the row).
  final Size size;

  @override
  State<Lucky16BetButton> createState() => _Lucky16BetButtonState();
}

class _Lucky16BetButtonState extends State<Lucky16BetButton> {
  bool _pressed = false;

  void _setPressed(bool pressed) {
    if (_pressed != pressed && mounted) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    // The look follows the controller: the board, the lock and a print in progress.
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final look = controller.look;
        final ready = look == Lucky16PrintLook.ready;
        final colours = lucky16BetLook(look);
        final layout = widget.layout;
        final radius = BorderRadius.circular(layout.buttonRadius);

        // The same face as Lucky16ActionButton's, without the red flash (BET's refusals come as
        // the screen's "BET" popup, from the controller).
        final face = DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colours.fill,
              stops: colours.stops,
            ),
            border: Border.all(color: colours.border, width: 2),
            boxShadow: [
              BoxShadow(color: colours.shadow, offset: const Offset(0, 4)),
              BoxShadow(color: colours.glow, offset: const Offset(0, 6), blurRadius: 14),
              const BoxShadow(color: Color(0x2E000000), offset: Offset(0, -3)),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: widget.size.height * 0.47,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: kLucky16ButtonGlossStops,
                        colors: kLucky16ButtonGloss,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Center(
                    child: LayoutBuilder(
                      builder: (context, c) {
                        final fontSize = fitLucky16FontSize(
                          text: kLucky16BetLabel,
                          style: const TextStyle(fontFamily: 'Oswald', fontWeight: FontWeight.w700, letterSpacing: 0.5),
                          maxWidth: c.maxWidth,
                          preferred: layout.designButtonFont,
                        );
                        return Text(
                          kLucky16BetLabel,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                            fontFamily: 'Oswald',
                            fontWeight: FontWeight.w700,
                            fontSize: fontSize,
                            letterSpacing: 0.5,
                            color: colours.textColor,
                            shadows: [Shadow(color: colours.textShadow, offset: const Offset(0, 2))],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        return Semantics(
          container: true,
          button: true,
          enabled: ready,
          excludeSemantics: true,
          label: 'Bet: buy and print a ticket for the chips on the board',
          onTap: ready ? controller.press : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: ready ? controller.press : null,
            onTapDown: ready ? (_) => _setPressed(true) : null,
            onTapUp: (_) => _setPressed(false),
            onTapCancel: () => _setPressed(false),
            child: SizedBox(
              width: widget.size.width,
              height: widget.size.height,
              child: AnimatedScale(
                scale: _pressed ? 0.94 : 1.0,
                duration: const Duration(milliseconds: 90),
                child: face,
              ),
            ),
          ),
        );
      },
    );
  }
}
