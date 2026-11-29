import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/stadium_models.dart';

/// Shared stadium selector dropdown menu entries used by both Home header and Stage 1.
List<PopupMenuEntry<String>> buildStadiumVenueMenuItems({
  required List<StadiumVenueInfo> venues,
  required List<MatchInfo> matches,
  required String activeStadiumId,
  required bool isDaylight,
  String keyPrefix = 'stadium_dropdown_item',
}) {
  final Color titleCol = isDaylight ? const Color(0xFF0F172A) : Colors.white;
  final Color subCol = isDaylight
      ? const Color(0xFF475569)
      : AppTheme.textSecondary;

  return venues.map((venue) {
    final isSelected = venue.id == activeStadiumId;
    final matchCount = matches.where((m) => m.stadiumId == venue.id).length;
    final badgeTextCol =
        ThemeData.estimateBrightnessForColor(venue.accentColor) ==
            Brightness.light
        ? Colors.black
        : Colors.white;

    return PopupMenuItem<String>(
      key: ValueKey('${keyPrefix}_${venue.id}'),
      value: venue.id,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: SizedBox(
        width: 244,
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              decoration: BoxDecoration(
                color: venue.accentColor,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                venue.shortCode,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: badgeTextCol,
                ),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    venue.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isSelected
                          ? FontWeight.w800
                          : FontWeight.w700,
                      color: titleCol,
                    ),
                  ),
                  Text(
                    '${venue.city} • $matchCount Laga',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, color: subCol),
                  ),
                ],
              ),
            ),
            if (isSelected) ...[
              const SizedBox(width: 6),
              Icon(
                Icons.check_circle_rounded,
                size: 16,
                color: venue.accentColor,
              ),
            ],
          ],
        ),
      ),
    );
  }).toList();
}

/// Full-screen continuous opening sequence mirroring the video reel flow:
/// 1. Loading curtain ("Loading the stadium" + Skip)
/// 2. Night fly-in over glowing Merah-Putih LED stadium + fireworks + title reveal
/// 3. Seamless rise into Daylight Vector City Map with minimalist Stadium & Match Dropdowns
class StadiumIntroOverlay extends StatelessWidget {
  final double progress; // 0.0 -> 1.0 across loading -> nightFlyIn -> home
  final Animation<double>? introAnimation;
  final bool isHomeSettled;
  final bool isHomeDaylight;
  final List<MatchInfo> matches;
  final MatchInfo match;
  final List<StadiumVenueInfo> venues;
  final String? selectedVenueId;
  final ValueChanged<String>? onSelectVenue;
  final ValueChanged<MatchInfo>? onSelectMatch;
  final int minPriceIdr;
  final int myOrdersCount;
  final VoidCallback onSkip;
  final VoidCallback onToggleDayNight;
  final VoidCallback onChooseSeats;
  final VoidCallback? onOpenMyTickets;

  const StadiumIntroOverlay({
    super.key,
    required this.progress,
    this.introAnimation,
    required this.isHomeSettled,
    required this.isHomeDaylight,
    this.matches = const [],
    required this.match,
    this.venues = const [],
    this.selectedVenueId,
    this.onSelectVenue,
    this.onSelectMatch,
    required this.minPriceIdr,
    this.myOrdersCount = 0,
    required this.onSkip,
    required this.onToggleDayNight,
    required this.onChooseSeats,
    this.onOpenMyTickets,
  });

  String _formatMinPrice(int amount) {
    if (amount >= 1000000) {
      final jt = amount / 1000000;
      return 'Rp ${jt.toStringAsFixed(jt % 1 == 0 ? 0 : 2)}jt';
    }
    return 'Rp ${(amount / 1000).round()}rb';
  }

  @override
  Widget build(BuildContext context) {
    final allMatches = matches.isNotEmpty ? matches : [match];
    final activeStadiumId = selectedVenueId ?? match.stadiumId;
    final stadiumMatches = allMatches
        .where((m) => m.stadiumId == activeStadiumId)
        .toList();
    final dropdownMatches = stadiumMatches.isEmpty
        ? allMatches
        : stadiumMatches;
    final activeMatch = dropdownMatches.any((m) => m.id == match.id)
        ? match
        : dropdownMatches.first;
    final itemMinPrice = activeMatch.minPriceIdr ?? minPriceIdr;

    final Animation<double> anim =
        introAnimation ?? AlwaysStoppedAnimation<double>(progress);

    final Color pillBg = isHomeDaylight
        ? Colors.white.withValues(alpha: 0.92)
        : const Color(0xFF0F172A).withValues(alpha: 0.82);
    final Color pillBorder = isHomeDaylight
        ? const Color(0xFFCBD5E1)
        : Colors.white.withValues(alpha: 0.18);
    final Color pillText = isHomeDaylight
        ? const Color(0xFF0F172A)
        : Colors.white;
    final Color pillMutedText = isHomeDaylight
        ? const Color(0xFF475569)
        : Colors.white70;
    final Color venuePillIconColor = isHomeDaylight
        ? Color.lerp(
            activeMatch.venueAccentColor,
            const Color(0xFF0F172A),
            0.18,
          )!
        : activeMatch.venueAccentColor;
    final List<BoxShadow>? pillShadow = isHomeDaylight
        ? const [
            BoxShadow(
              color: Color(0x1A0F172A),
              blurRadius: 10,
              offset: Offset(0, 3),
            ),
          ]
        : null;

    final String heroHeadline = switch (activeMatch.stadiumId) {
      'jis' => 'Jakarta\nInternational',
      'gbla' => 'Gelora Bandung\nLautan Api',
      _ => 'Gelora Bung\nKarno',
    };

    // Pre-build heavy static UI subtrees once so 60fps animation frames only update transforms/opacity.
    final Widget nightHeroChild = IgnorePointer(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${activeMatch.venueCity.toUpperCase()} • INDONESIA',
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.accent,
                  letterSpacing: 1.8,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                heroHeadline,
                style: const TextStyle(
                  fontSize: 32,
                  height: 1.06,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                activeMatch.stadiumName,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: Colors.white.withValues(alpha: 0.78),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final Widget skipButtonChild = SafeArea(
      top: false,
      child: TextButton(
        key: const ValueKey('intro_skip_button'),
        style: TextButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: 0.12),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
          ),
        ),
        onPressed: onSkip,
        child: const Text(
          'Skip >',
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
      ),
    );

    final Color stadiumMenuBg = isHomeDaylight
        ? Colors.white
        : AppTheme.surfaceElevated;
    final ShapeBorder stadiumMenuShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(
        color: isHomeDaylight
            ? const Color(0xFFE2E8F0)
            : Colors.white.withValues(alpha: 0.14),
      ),
    );
    final AppPalette sheetPal = isHomeDaylight
        ? AppPalette.light
        : AppPalette.dark;
    final Color matchBadgeBg = isHomeDaylight
        ? const Color(0xFFEFF6FF)
        : sheetPal.accent.withValues(alpha: 0.16);
    final Color matchBadgeBorder = isHomeDaylight
        ? const Color(0xFFBFDBFE)
        : sheetPal.accent.withValues(alpha: 0.45);
    final Color matchBadgeFg = isHomeDaylight
        ? const Color(0xFF1D4ED8)
        : sheetPal.accent;

    final Widget headerChild = SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: PopupMenuButton<String>(
                key: const ValueKey('stadium_dropdown_button'),
                enabled: venues.isNotEmpty && onSelectVenue != null,
                initialValue: activeStadiumId,
                offset: const Offset(0, 44),
                color: stadiumMenuBg,
                shape: stadiumMenuShape,
                elevation: 8,
                onSelected: (venueId) => onSelectVenue?.call(venueId),
                itemBuilder: (_) => buildStadiumVenueMenuItems(
                  venues: venues,
                  matches: allMatches,
                  activeStadiumId: activeStadiumId,
                  isDaylight: isHomeDaylight,
                ),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: pillBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: activeMatch.venueAccentColor.withValues(
                        alpha: isHomeDaylight ? 0.65 : 0.55,
                      ),
                    ),
                    boxShadow: pillShadow,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.stadium_outlined,
                        size: 13.5,
                        color: venuePillIconColor,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          '${activeMatch.venueShortCode} • ${activeMatch.venueCity}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: pillText,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 15,
                        color: pillMutedText,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onOpenMyTickets != null) ...[
                  InkWell(
                    key: const ValueKey('home_my_tickets_button'),
                    onTap: onOpenMyTickets,
                    borderRadius: BorderRadius.circular(999),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: pillBg,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: myOrdersCount > 0
                              ? sheetPal.primary.withValues(alpha: 0.65)
                              : pillBorder,
                        ),
                        boxShadow: pillShadow,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.confirmation_number_outlined,
                            size: 14,
                            color: myOrdersCount > 0
                                ? sheetPal.primary
                                : pillText,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Tiket Saya',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: pillText,
                            ),
                          ),
                          if (myOrdersCount > 0) ...[
                            const SizedBox(width: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5.5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: sheetPal.primaryFill,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '$myOrdersCount',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w900,
                                  color: sheetPal.onPrimaryFill,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                InkWell(
                  key: const ValueKey('home_daylight_toggle'),
                  onTap: onToggleDayNight,
                  borderRadius: BorderRadius.circular(999),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: pillBg,
                      shape: BoxShape.circle,
                      border: Border.all(color: pillBorder),
                      boxShadow: pillShadow,
                    ),
                    child: Icon(
                      isHomeDaylight ? Icons.nightlight_round : Icons.wb_sunny,
                      size: 16,
                      color: isHomeDaylight
                          ? const Color(0xFF1E293B)
                          : AppTheme.vipGold,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    final Widget sheetChild = RepaintBoundary(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: sheetPal.surface.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: isHomeDaylight ? Colors.white : sheetPal.border,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: isHomeDaylight ? 0.18 : 0.45,
              ),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Upcoming matches',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17.5,
                      fontWeight: FontWeight.w900,
                      color: sheetPal.textPrimary,
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: matchBadgeBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: matchBadgeBorder),
                  ),
                  child: Text(
                    '${activeMatch.venueShortCode} • ${dropdownMatches.length} Laga',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: matchBadgeFg,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            PopupMenuButton<MatchInfo>(
              key: const ValueKey('match_dropdown_button'),
              initialValue: activeMatch,
              color: stadiumMenuBg,
              elevation: 8,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: sheetPal.border),
              ),
              onSelected: (selected) => onSelectMatch?.call(selected),
              itemBuilder: (_) => dropdownMatches.map((item) {
                final isSelected = item.id == activeMatch.id;
                final priceText = _formatMinPrice(
                  item.minPriceIdr ?? minPriceIdr,
                );
                return PopupMenuItem<MatchInfo>(
                  key: ValueKey('match_dropdown_item_${item.id}'),
                  value: item,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  child: SizedBox(
                    width: 266,
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? sheetPal.primary
                                : sheetPal.border,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${item.homeTeam} vs ${item.awayTeam}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: isSelected
                                      ? FontWeight.w800
                                      : FontWeight.w700,
                                  color: sheetPal.textPrimary,
                                ),
                              ),
                              Text(
                                '${item.competition} • ${item.kickoffLabel} • $priceText',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: sheetPal.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isSelected) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.check_circle_rounded,
                            size: 16,
                            color: matchBadgeFg,
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }).toList(),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                decoration: BoxDecoration(
                  color: sheetPal.surfaceElevated,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: sheetPal.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _CircleTeamPill(
                          label: TeamVisualHelper.code(activeMatch.homeTeam),
                          color: TeamVisualHelper.color(activeMatch.homeTeam),
                          isLightMode: isHomeDaylight,
                          size: 28,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              activeMatch.homeTeam,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: sheetPal.textPrimary,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                        ),
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6.5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: sheetPal.surfaceMuted,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'VS',
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w900,
                              color: sheetPal.textSecondary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              activeMatch.awayTeam,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: sheetPal.textPrimary,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        _CircleTeamPill(
                          label: TeamVisualHelper.code(activeMatch.awayTeam),
                          color: TeamVisualHelper.color(activeMatch.awayTeam),
                          isLightMode: isHomeDaylight,
                          size: 28,
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: sheetPal.surfaceMuted,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: sheetPal.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: sheetPal.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            activeMatch.competition,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: sheetPal.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          Icons.schedule_rounded,
                          size: 11,
                          color: matchBadgeFg,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            '${activeMatch.kickoffLabel} • ${activeMatch.countdownLabel}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: matchBadgeFg,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        activeMatch.availableSeatsTotal != null
                            ? 'Harga mulai • ${activeMatch.availableSeatsTotal} kursi'
                            : 'Harga mulai',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: sheetPal.textMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        _formatMinPrice(itemMinPrice),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: sheetPal.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton(
                  key: const ValueKey('choose_seats_button'),
                  style: FilledButton.styleFrom(
                    backgroundColor: isHomeDaylight
                        ? const Color(0xFF1D4ED8)
                        : sheetPal.primaryFill,
                    foregroundColor: isHomeDaylight
                        ? Colors.white
                        : sheetPal.onPrimaryFill,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: onChooseSeats,
                  child: const Text(
                    'Choose seats',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        // 1. Phase A: Initial Loading Screen ("Loading the stadium")
        if (!isHomeSettled)
          AnimatedBuilder(
            animation: anim,
            builder: (context, _) {
              final t = anim.value;
              final double loadingCurtainOpacity = (1.0 - ((t - 0.12) / 0.08))
                  .clamp(0.0, 1.0);
              if (loadingCurtainOpacity <= 0.01) {
                return const SizedBox.shrink();
              }
              final content = Container(
                color: const Color(0xFF0A1D3D),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text(
                      'Loading the stadium',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFCBD5E1),
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: 116,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: (t / 0.16).clamp(0.08, 1.0),
                          minHeight: 2.5,
                          backgroundColor: Colors.white12,
                          color: const Color(0xFF60A5FA),
                        ),
                      ),
                    ),
                  ],
                ),
              );
              if (loadingCurtainOpacity >= 0.999) {
                return content;
              }
              return IgnorePointer(
                ignoring: loadingCurtainOpacity < 0.2,
                child: Opacity(opacity: loadingCurtainOpacity, child: content),
              );
            },
          ),

        // 2. Phase B: Night Fly-In Monumental Stadium Title Overlay
        if (!isHomeSettled)
          AnimatedBuilder(
            animation: anim,
            child: nightHeroChild,
            builder: (context, child) {
              final t = anim.value;
              final double nightHeroOpacity = t < 0.16
                  ? 0.0
                  : t < 0.25
                  ? ((t - 0.16) / 0.09).clamp(0.0, 1.0)
                  : t < 0.64
                  ? 1.0
                  : (1.0 - (t - 0.64) / 0.12).clamp(0.0, 1.0);
              if (nightHeroOpacity <= 0.01) {
                return const SizedBox.shrink();
              }
              if (nightHeroOpacity >= 0.999) {
                return child!;
              }
              return Opacity(opacity: nightHeroOpacity, child: child);
            },
          ),

        // 3. Skip Button visible throughout Loading & Night Fly-In
        if (!isHomeSettled)
          Positioned(
            right: 18,
            bottom: 24,
            child: AnimatedBuilder(
              animation: anim,
              child: skipButtonChild,
              builder: (context, child) {
                if (anim.value >= 0.82) return const SizedBox.shrink();
                return child!;
              },
            ),
          ),

        // 4. Phase C: Aerial Home Header + Day/Night Switch + "Upcoming matches" Sheet
        if (isHomeSettled) ...[
          Positioned(top: 0, left: 0, right: 0, child: headerChild),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: SafeArea(top: false, child: sheetChild),
          ),
        ] else ...[
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: AnimatedBuilder(
              animation: anim,
              child: headerChild,
              builder: (context, child) {
                final reveal = ((anim.value - 0.76) / 0.24).clamp(0.0, 1.0);
                final easedCard = Curves.easeOutCubic
                    .transform(reveal)
                    .clamp(0.0, 1.0);
                if (easedCard <= 0.01) return const SizedBox.shrink();
                if (easedCard >= 0.999) return child!;
                return Opacity(opacity: easedCard, child: child);
              },
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: SafeArea(
              top: false,
              child: AnimatedBuilder(
                animation: anim,
                child: sheetChild,
                builder: (context, child) {
                  final reveal = ((anim.value - 0.76) / 0.24).clamp(0.0, 1.0);
                  final easedCard = Curves.easeOutCubic
                      .transform(reveal)
                      .clamp(0.0, 1.0);
                  if (easedCard <= 0.01) return const SizedBox.shrink();
                  final Widget framed = easedCard >= 0.999
                      ? child!
                      : Opacity(opacity: easedCard, child: child);
                  return Transform.translate(
                    offset: Offset(0, (1.0 - easedCard) * 90),
                    child: framed,
                  );
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _CircleTeamPill extends StatelessWidget {
  final String label;
  final Color color;
  final bool isLightMode;
  final double size;

  const _CircleTeamPill({
    required this.label,
    required this.color,
    this.isLightMode = true,
    this.size = 38,
  });

  @override
  Widget build(BuildContext context) {
    final Color effectiveColor = isLightMode
        ? color
        : Color.lerp(color, Colors.white, 0.35)!;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: effectiveColor.withValues(alpha: isLightMode ? 0.12 : 0.18),
        shape: BoxShape.circle,
        border: Border.all(
          color: effectiveColor.withValues(alpha: isLightMode ? 0.35 : 0.55),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w900,
          color: effectiveColor,
        ),
      ),
    );
  }
}
