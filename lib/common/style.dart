import 'package:material_ui/material_ui.dart'
    show
        BorderRadius,
        Radius,
        BoxConstraints,
        ButtonStyle,
        Curves,
        VisualDensity;

abstract final class Style {
  static const cardSpace = 8.0;
  static const safeSpace = 12.0;
  static const mdRadius = BorderRadius.all(imgRadius);
  static const imgRadius = Radius.circular(10);
  static const cardRadius = BorderRadius.all(Radius.circular(12));
  static const borderRadius6 = BorderRadius.all(.circular(6));
  static const aspectRatio = 16 / 10;
  static const aspectRatio16x9 = 16 / 9;
  static const aspectRatio3x4 = 3 / 4;
  static const imgMaxRatio = 2.6;
  static const bottomSheetRadius = BorderRadius.vertical(top: .circular(18));

  static const durationFast = Duration(milliseconds: 90);
  static const durationBase = Duration(milliseconds: 260);
  static const curveStandard = Curves.easeOutCubic;
  static const curveEmphasized = Curves.easeOutBack;

  static const dialogFixedConstraints = BoxConstraints.tightFor(width: 420);
  static const topBarHeight = 52.0;
  static const buttonStyle = ButtonStyle(
    visualDensity: VisualDensity(horizontal: -2, vertical: -1.25),
    tapTargetSize: .shrinkWrap,
  );
  static const placeHolder = '\uFFFC';
}
