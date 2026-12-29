import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/theme_color.dart';
import 'app_motion.dart';

// The app's look in one place: the design values below, and [buildTheme], which applies
// them to every Material component. Restyle here rather than in individual widgets.

// region shapes

// Corner radii follow the card's role: the big status card is the hero and gets the
// extra-large shape; the smaller cards around it share one radius so they read as a group.

/// Status card.
const kHeroRadius = 28.0;

/// Traffic, usage and banner cards.
const kCardRadius = 24.0;

/// Material's default card radius, for the other cards in the app.
const kSmallCardRadius = 16.0;

/// Dialogs (Material's default radius).
const kDialogRadius = 28.0;

/// Menus and dropdown lists.
const kMenuRadius = 16.0;

/// Text fields and dropdown fields, like the small cards they sit in.
const kInputRadius = 18.0;

/// Superellipse ("squircle") corners everywhere: they blend into the edges more smoothly
/// than circular ones.
RoundedSuperellipseBorder roundedShape(
  double radius, {
  BorderSide side = BorderSide.none,
}) => RoundedSuperellipseBorder(
  borderRadius: BorderRadius.circular(radius),
  side: side,
);

// endregion

// region form spacing

/// Space between stacked fields in a form card (fragments, noises).
const kFieldGap = 16.0;

/// Space on each side of the "–" between a min and a max field.
const kRangeDashGap = 12.0;

// endregion

/// The app theme for [brightness], with the palette seeded from [color] (picked in Settings).
ThemeData buildTheme(Brightness brightness, ThemeColor color, {double fontSizeFactor = 1, Color? accentColor}) {
  final scheme = ColorScheme.fromSeed(
    seedColor: accentColor ?? color.seed,
    brightness: brightness,
  );
  final theme = _buildTheme(scheme);
  // No letter spacing: Material's (up to 0.5) is tuned for Roboto. It's applied to the finished
  // theme's text styles, which already carry the colors and font; to turn it off, return
  // `theme` instead.
  // return theme.copyWith(textTheme: _withoutLetterSpacing(theme.textTheme));
  return theme.copyWith(textTheme: theme.textTheme.apply(fontSizeFactor: fontSizeFactor.clamp(0.8, 1.2).toDouble()));
}

ThemeData _buildTheme(ColorScheme scheme) {
  final inputDecoration = InputDecorationTheme(
    filled: true,
    fillColor: scheme.surface.withOpacity(.58),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(kInputRadius),
      borderSide: BorderSide(color: scheme.outlineVariant.withOpacity(.35)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(kInputRadius),
      borderSide: BorderSide(color: scheme.outlineVariant.withOpacity(.35)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(kInputRadius),
      borderSide: BorderSide(color: scheme.primary.withOpacity(.8), width: 1.5),
    ),
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    // Consistent motion when navigating between every screen.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: AppPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: AppPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: AppPageTransitionsBuilder(),
        TargetPlatform.fuchsia: AppPageTransitionsBuilder(),
      },
    ),
    fontFamily: 'Baloo',
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      shape: roundedShape(16),
      selectedTileColor: scheme.primary.withOpacity(.12),
      iconColor: scheme.onSurfaceVariant,
      textColor: scheme.onSurface,
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: scheme.surface.withOpacity(.94),
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(28)),
      ),
      elevation: 12,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surface.withOpacity(.96),
      surfaceTintColor: Colors.transparent,
      shape: roundedShape(kMenuRadius, side: BorderSide(color: scheme.outlineVariant.withOpacity(.28))),
      elevation: 14,
    ),
    // Superellipse corners for every card and dialog.
    cardTheme: CardThemeData(color: scheme.surface.withOpacity(.72), shape: roundedShape(kCardRadius, side: BorderSide(color: scheme.outlineVariant.withOpacity(.30))), elevation: 0, margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5)),
    dialogTheme: DialogThemeData(
      shape: roundedShape(kDialogRadius, side: BorderSide(color: scheme.outlineVariant.withOpacity(.30))),
      backgroundColor: scheme.surface.withOpacity(.96),
      elevation: 18,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface.withOpacity(.94),
      modalBackgroundColor: scheme.surface.withOpacity(.96),
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: roundedShape(28, side: BorderSide(color: scheme.outlineVariant.withOpacity(.28))),
      clipBehavior: Clip.antiAlias,
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      elevation: 0,
      backgroundColor: scheme.surface.withOpacity(.82),
      indicatorColor: scheme.primary.withOpacity(.16),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
        color: states.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant,
      )),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainerHighest.withOpacity(.48),
      selectedColor: scheme.primary.withOpacity(.16),
      side: BorderSide(color: scheme.outlineVariant.withOpacity(.28)),
      shape: roundedShape(16),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      labelStyle: TextStyle(color: scheme.onSurface),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected) ? scheme.onPrimary : scheme.outline),
      trackColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected) ? scheme.primary.withOpacity(.72) : scheme.surfaceContainerHighest),
      trackOutlineColor: WidgetStatePropertyAll(scheme.outlineVariant.withOpacity(.35)),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      side: BorderSide(color: scheme.outline.withOpacity(.7), width: 1.4),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearTrackColor: scheme.primary.withOpacity(.12),
      circularTrackColor: scheme.primary.withOpacity(.12),
      linearMinHeight: 5,
    ),
    // One style for every text and dropdown field. For filled fields instead of outlined:
    // InputDecorationTheme(filled: true, border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: …)).
    inputDecorationTheme: inputDecoration,
    menuTheme: MenuThemeData(
      style: MenuStyle(
        shape: WidgetStatePropertyAll(roundedShape(kMenuRadius)),
      ),
    ),
    // DropdownMenu doesn't fall back to the theme's inputDecorationTheme (it'd get Flutter's
    // 4 px corners), so its field gets the same one.
    dropdownMenuTheme: DropdownMenuThemeData(
      inputDecorationTheme: inputDecoration,
      menuStyle: MenuStyle(
        shape: WidgetStatePropertyAll(roundedShape(kMenuRadius)),
      ),
    ),
    // Floating messages, shaped like the small cards.
    appBarTheme: AppBarTheme(centerTitle: false, elevation: 0, scrolledUnderElevation: 0, backgroundColor: scheme.surface.withOpacity(.82), surfaceTintColor: Colors.transparent, titleTextStyle: TextStyle(color: scheme.onSurface, fontSize: 20, fontWeight: FontWeight.w800, fontFamily: 'Baloo')),
    filledButtonTheme: FilledButtonThemeData(style: ButtonStyle(
      shape: WidgetStatePropertyAll(roundedShape(18)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18, vertical: 14)),
      animationDuration: const Duration(milliseconds: 220),
      overlayColor: WidgetStatePropertyAll(scheme.onPrimary.withOpacity(.10)),
      elevation: const WidgetStatePropertyAll(1),
    )),
    outlinedButtonTheme: OutlinedButtonThemeData(style: ButtonStyle(
      shape: WidgetStatePropertyAll(roundedShape(18)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16, vertical: 13)),
      animationDuration: const Duration(milliseconds: 220),
      side: WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant.withOpacity(.55))),
      overlayColor: WidgetStatePropertyAll(scheme.primary.withOpacity(.08)),
    )),
    // Telegram-inspired translucent circular surfaces for icon actions across the app.
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(CircleBorder()),
        fixedSize: const WidgetStatePropertyAll(Size(44, 44)),
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
          scheme.primary.withOpacity(states.contains(WidgetState.pressed) ? .20 : .09)),
        side: WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant.withOpacity(.22))),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(10)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: roundedShape(kSmallCardRadius),
    ),
    // Material Symbols Rounded variable axes; tweak here to restyle every icon.
    iconTheme: IconThemeData(
      color: scheme.onSurfaceVariant,
      fill: 0,
      weight: 400,
      grade: 0,
      opticalSize: 24,
    ),
  );
}
