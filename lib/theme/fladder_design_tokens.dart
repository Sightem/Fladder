import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/themes_data.dart';

/// Cohesive dark-first monochrome palette + single Netflix-inspired accent (`#E50914`),
/// tailored for Apple HIG clarity and native iOS ergonomics.
abstract final class FladderPalette {
  static const Color canvas = Color(0xFF000000);
  static const Color surface1 = Color(0xFF141416);
  static const Color surface2 = Color(0xFF1B1B1F);
  static const Color surface3 = Color(0xFF232326);
  static const Color surfaceElevated = Color(0xFF2C2C30);

  static const Color borderHairline = Color(0x1AFFFFFF);
  static const Color borderSubtle = Color(0x26FFFFFF);
  static const Color borderStrong = Color(0x38FFFFFF);

  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFA1A1AA);
  static const Color textMuted = Color(0xFF8E8E93);

  /// Single restrained brand accent used strictly for progress bars, active
  /// indicators, selected checkboxes, and notification badges.
  static const Color accent = Color(0xFFE50914);
  static const Color accentSoft = Color(0x24E50914);

  /// iOS 26 Liquid Glass floating surface colors.
  static const Color glassFill = Color(0xCC16161A);
  static const Color glassActivePill = Color(0x1FFFFFFF);
  static const Color glassButtonFill = Color(0xB818181C);

  static const ColorScheme monochromeDarkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: accent,
    onPrimary: textPrimary,
    primaryContainer: Color(0xFF331114),
    onPrimaryContainer: textPrimary,
    secondary: textPrimary,
    onSecondary: canvas,
    secondaryContainer: surface3,
    onSecondaryContainer: textPrimary,
    tertiary: textSecondary,
    onTertiary: canvas,
    tertiaryContainer: surface2,
    onTertiaryContainer: textPrimary,
    error: Color(0xFFFF453A),
    onError: textPrimary,
    errorContainer: Color(0xFF3B1214),
    onErrorContainer: Color(0xFFFFB4AB),
    surface: canvas,
    onSurface: textPrimary,
    surfaceDim: canvas,
    surfaceBright: surfaceElevated,
    surfaceContainerLowest: canvas,
    surfaceContainerLow: surface1,
    surfaceContainer: surface2,
    surfaceContainerHigh: surface3,
    surfaceContainerHighest: surfaceElevated,
    onSurfaceVariant: textSecondary,
    outline: borderSubtle,
    outlineVariant: borderHairline,
    shadow: canvas,
    scrim: Color(0xCC000000),
    inverseSurface: textPrimary,
    onInverseSurface: canvas,
    inversePrimary: accent,
  );
}

/// Apple HIG helpers: platform detection, haptics, physics, and typography.
abstract final class AppleHig {
  static bool isApplePlatform(BuildContext context) {
    final platform = Theme.of(context).platform;
    return platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
  }

  static bool get isAppleTarget =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);

  /// True for handheld phone devices in BOTH portrait and landscape (`shortestSide < 600`),
  /// preventing iPhones from morphing into tablet/desktop layouts when rotating or closing video.
  static bool isPhoneLayout(BuildContext context) {
    final adaptive = AdaptiveLayout.maybeOf(context)?.data;
    if (adaptive == null) {
      return MediaQuery.sizeOf(context).shortestSide < 600;
    }
    if (adaptive.isDesktop ||
        kIsWeb ||
        adaptive.viewSize == ViewSize.television ||
        adaptive.inputDevice == InputDevice.dPad) {
      return adaptive.viewSize == ViewSize.phone;
    }
    return MediaQuery.sizeOf(context).shortestSide < 600;
  }

  static ScrollPhysics scrollPhysics(BuildContext context) {
    return isApplePlatform(context)
        ? const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics())
        : const AlwaysScrollableScrollPhysics();
  }

  static void selectionHaptic() {
    if (kIsWeb) return;
    HapticFeedback.selectionClick();
  }

  static void lightHaptic() {
    if (kIsWeb) return;
    HapticFeedback.lightImpact();
  }

  static void mediumHaptic() {
    if (kIsWeb) return;
    HapticFeedback.mediumImpact();
  }

  static const List<FontFeature> tabularNumbers = [FontFeature.tabularFigures()];

  static TextStyle titleStyle(BuildContext context, {double size = 22, FontWeight weight = FontWeight.w700}) {
    return TextStyle(
      fontSize: size,
      fontWeight: weight,
      letterSpacing: size >= 22 ? -0.4 : -0.2,
      color: FladderPalette.textPrimary,
      height: 1.18,
    );
  }

  static TextStyle sectionHeaderStyle(BuildContext context) {
    return const TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
      color: FladderPalette.textPrimary,
    );
  }

  static TextStyle metaStyle({Color color = FladderPalette.textSecondary, double size = 13}) {
    return TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w500,
      color: color,
      fontFeatures: tabularNumbers,
    );
  }
}

/// Ensures dark-surface mobile views and modal sheets always inherit a dark Material/Cupertino
/// theme and light status-bar icons, even when the user's app ThemeMode is set to Light or System.
class FladderDarkScope extends StatelessWidget {
  final Widget child;

  const FladderDarkScope({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    final darkTheme = ThemesData.maybeOf(context)?.dark ??
        ThemeData.dark(useMaterial3: true).copyWith(
          colorScheme: FladderPalette.monochromeDarkScheme,
          scaffoldBackgroundColor: FladderPalette.canvas,
        );
    return Theme(
      data: darkTheme,
      child: CupertinoTheme(
        data: MaterialBasedCupertinoThemeData(materialTheme: darkTheme),
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: child,
        ),
      ),
    );
  }
}

/// Adaptive loading spinner: CupertinoActivityIndicator on Apple platforms.
class FladderAdaptiveSpinner extends StatelessWidget {
  final double radius;
  final Color color;

  const FladderAdaptiveSpinner({
    this.radius = 11,
    this.color = FladderPalette.textSecondary,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (AppleHig.isApplePlatform(context)) {
      return CupertinoActivityIndicator(radius: radius, color: color);
    }
    return SizedBox(
      width: radius * 2,
      height: radius * 2,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: color,
      ),
    );
  }
}

/// Liquid Glass container with specular hairline border and optional backdrop blur.
class FladderLiquidGlass extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final Color? fillColor;
  final Color? borderColor;
  final double blurSigma;
  final bool enableBlur;
  final EdgeInsetsGeometry? padding;
  final List<BoxShadow>? boxShadow;

  const FladderLiquidGlass({
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(31)),
    this.fillColor,
    this.borderColor,
    this.blurSigma = 26,
    this.enableBlur = true,
    this.padding,
    this.boxShadow,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveShadows = boxShadow ??
        const [
          BoxShadow(
            color: Color(0x88000000),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ];

    final innerDecoration = BoxDecoration(
      color: fillColor ?? FladderPalette.glassFill,
      borderRadius: borderRadius,
      border: Border.all(
        color: borderColor ?? FladderPalette.borderSubtle,
        width: 0.75,
      ),
    );

    final content = Container(
      padding: padding,
      decoration: innerDecoration,
      child: child,
    );

    final clipped = enableBlur
        ? ClipRRect(
            borderRadius: borderRadius,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
              child: content,
            ),
          )
        : ClipRRect(
            borderRadius: borderRadius,
            child: content,
          );

    if (effectiveShadows.isEmpty) {
      return clipped;
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: effectiveShadows,
      ),
      child: clipped,
    );
  }
}

/// Apple HIG minimum 44x44 touch target wrapper around circular or icon actions.
class FladderCircularIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final double visualSize;
  final double iconSize;
  final Color? backgroundColor;
  final Color? iconColor;
  final Color? borderColor;
  final bool showBadgeDot;

  const FladderCircularIconButton({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.visualSize = 36,
    this.iconSize = 20,
    this.backgroundColor,
    this.iconColor,
    this.borderColor,
    this.showBadgeDot = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final button = Semantics(
      button: true,
      label: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  AppleHig.lightHaptic();
                  onTap!();
                },
          borderRadius: BorderRadius.circular(22),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: visualSize,
                    height: visualSize,
                    decoration: BoxDecoration(
                      color: backgroundColor ?? Colors.transparent,
                      shape: BoxShape.circle,
                      border: borderColor != null ? Border.all(color: borderColor!, width: 1) : null,
                    ),
                    child: Icon(
                      icon,
                      size: iconSize,
                      color: iconColor ?? FladderPalette.textPrimary,
                    ),
                  ),
                  if (showBadgeDot)
                    Positioned(
                      right: backgroundColor != null ? 0 : -1,
                      top: backgroundColor != null ? 0 : -1,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: FladderPalette.accent,
                          shape: BoxShape.circle,
                          border: Border.all(color: FladderPalette.canvas, width: 1.5),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, excludeFromSemantics: true, child: button);
    }
    return button;
  }
}

/// Crisp monochrome pill chip (active = solid white/black text, inactive = graphite/border).
class FladderPillChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? leadingIcon;
  final IconData? trailingIcon;
  final EdgeInsetsGeometry padding;

  const FladderPillChip({
    required this.label,
    this.selected = false,
    this.onTap,
    this.leadingIcon,
    this.trailingIcon,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? FladderPalette.canvas : FladderPalette.textPrimary;
    final bg = selected ? FladderPalette.textPrimary : FladderPalette.surface3;
    final border = selected ? FladderPalette.textPrimary : FladderPalette.borderSubtle;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  AppleHig.selectionHaptic();
                  onTap!();
                },
          borderRadius: BorderRadius.circular(20),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: padding,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: border, width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leadingIcon != null) ...[
                  Icon(leadingIcon, size: 14, color: fg),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: fg,
                    letterSpacing: -0.1,
                  ),
                ),
                if (trailingIcon != null) ...[
                  const SizedBox(width: 4),
                  Icon(trailingIcon, size: 14, color: fg.withValues(alpha: 0.85)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Native iOS modal bottom sheet drag handle & header.
class FladderSheetHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final VoidCallback? onClose;

  const FladderSheetHeader({
    required this.title,
    this.subtitle,
    this.onClose,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 10),
        Container(
          width: 36,
          height: 5,
          decoration: BoxDecoration(
            color: const Color(0x4DFFFFFF),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppleHig.titleStyle(context, size: 20),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        style: AppleHig.metaStyle(size: 13),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              FladderCircularIconButton(
                icon: LucideIcons.x,
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                visualSize: 32,
                iconSize: 16,
                backgroundColor: FladderPalette.surface3,
                borderColor: FladderPalette.borderHairline,
                onTap: onClose ?? () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
