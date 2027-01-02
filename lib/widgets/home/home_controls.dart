import 'package:material_ui/material_ui.dart';

import '../../services/game_art.dart' show GamePicture;
import '../../services/home_layout.dart';
import '../../strings.dart';
import '../../theme/ui_tokens.dart';
import '../ui/ui_dropdown.dart';
import '../ui/ui_focusable.dart';
import '../ui/ui_switch.dart';
import 'home_section.dart' show FoundPictures, homePictureChoice;

/// A number with minus and plus beside it, under its [label]. Each stops at
/// its limit.
class HomeStepper extends StatelessWidget {
  final String label;
  final int value;
  final String less;
  final String more;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  const HomeStepper({
    super.key,
    required this.label,
    required this.value,
    required this.less,
    required this.more,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    Widget step(IconData icon, String tip, int to) {
      final run = to < min || to > max ? null : () => onChanged(to);
      return Tooltip(
        message: tip,
        child: Semantics(
          button: true,
          enabled: run != null,
          child: UiFocusable(
            onPressed: run,
            borderRadius: ui.roundMd,
            flourish: FocusFlourish.none,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: run,
              child: SizedBox.square(
                dimension: 36,
                child: Icon(icon,
                    size: 16,
                    color: run == null
                        ? ui.text.withValues(alpha: 0.3)
                        : ui.text),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label,
            style: ui.body.copyWith(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Container(
          height: 36,
          decoration: BoxDecoration(
            borderRadius: ui.roundMd,
            border: Border.all(color: ui.border, width: ui.borderWidth),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              step(Icons.remove, less, value - 1),
              Container(
                width: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border.symmetric(
                      vertical: BorderSide(color: ui.hairline)),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('$value',
                      style: ui.body.copyWith(fontWeight: FontWeight.w600)),
                ),
              ),
              step(Icons.add, more, value + 1),
            ],
          ),
        ),
      ],
    );
  }
}


/// The steppers for a grid's columns and rows.
List<Widget> homeGridSteppers(
        HomeGameGrid grid, ValueChanged<HomeGameGrid> onChanged) =>
    [
      HomeStepper(
        label: HomeEditStrings.columns,
        value: grid.columns,
        less: HomeEditStrings.fewerColumns,
        more: HomeEditStrings.moreColumns,
        min: 1,
        max: HomeGameGrid.maxColumns,
        onChanged: (n) => onChanged(grid.sized(n, grid.rows)),
      ),
      HomeStepper(
        label: HomeEditStrings.rows,
        value: grid.rows,
        less: HomeEditStrings.fewerRows,
        more: HomeEditStrings.moreRows,
        min: 1,
        max: HomeGameGrid.maxRows,
        onChanged: (n) => onChanged(grid.sized(grid.columns, n)),
      ),
    ];

/// The type of picture a section shows its games with: Automatic, then every
/// type, grayed out where its games have none. A chosen type they lack reads
/// Automatic, which is what they show.
class HomePictureField extends StatelessWidget {
  final GamePicture? value;
  final FoundPictures pictures;
  final ValueChanged<GamePicture?> onChanged;

  const HomePictureField({
    super.key,
    required this.value,
    required this.pictures,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(HomeEditStrings.picture,
              style: context.ui.body
                  .copyWith(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          UiDropdown<GamePicture?>(
            value: pictures.found.contains(value) ? value : null,
            expand: true,
            disabled: GamePicture.values.toSet().difference(pictures.found),
            items: [
              (value: null, label: HomeEditStrings.pictureAuto),
              for (final type in GamePicture.values)
                (value: type, label: homePictureChoice(type, pictures)),
            ],
            onChanged: onChanged,
          ),
        ],
      );
}

/// A switch with what it turns on before it.
class HomeSwitchRow extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const HomeSwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(child: Text(label, style: context.ui.body)),
              const SizedBox(width: 12),
              UiSwitch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      );
}
