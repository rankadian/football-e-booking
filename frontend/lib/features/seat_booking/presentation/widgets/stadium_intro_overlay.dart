import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/stadium_models.dart';

/// Full-screen continuous opening sequence mirroring the video reel flow:
/// 1. Loading curtain ("Loading the stadium" + Skip)
/// 2. Night fly-in over glowing Merah-Putih LED stadium + fireworks + title reveal
/// 3. Seamless rise into Daylight Vector City Map with frosted "Upcoming matches" sheet
class StadiumIntroOverlay extends StatefulWidget {
  final double progress; // 0.0 -> 1.0 across loading -> nightFlyIn -> home
  final Animation<double>? introAnimation;
  final bool isHomeSettled;
  final bool isHomeDaylight;
  final List<MatchInfo> matches;
  final MatchInfo match;
  final List<StadiumVenueInfo> venues;
  final String? selectedVenueId;
  final ValueChanged<String?>? onSelectVenue;
  final VoidCallback? onOpenVenuePicker;
  final int minPriceIdr;
  final int myOrdersCount;
  final VoidCallback onSkip;
  final VoidCallback onToggleDayNight;
  final VoidCallback onChooseSeats;
  final ValueChanged<MatchInfo>? onChooseMatch;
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
    this.onOpenVenuePicker,
    required this.minPriceIdr,
    this.myOrdersCount = 0,
    required this.onSkip,
    required this.onToggleDayNight,
    required this.onChooseSeats,
    this.onChooseMatch,
    this.onOpenMyTickets,
  });

  @override
  State<StadiumIntroOverlay> createState() => _StadiumIntroOverlayState();
}

class _StadiumIntroOverlayState extends State<StadiumIntroOverlay> {
  static const List<String> _filters = ['Semua', 'Piala Dunia', 'Liga 1'];
  String _selectedFilter = 'Semua';

  String _formatMinPrice(int amount) {
    if (amount >= 1000000) {
      final jt = amount / 1000000;
      return 'Rp ${jt.toStringAsFixed(jt % 1 == 0 ? 0 : 2)}jt';
    }
    return 'Rp ${(amount / 1000).round()}rb';
  }

  List<MatchInfo> _filteredMatches(List<MatchInfo> source) {
    final venueFiltered = widget.selectedVenueId == null
        ? source
        : source.where((m) => m.stadiumId == widget.selectedVenueId).toList();
    final base = venueFiltered.isEmpty ? source : venueFiltered;
    if (_selectedFilter == 'Semua') return base;
    final needle = _selectedFilter.toLowerCase();
    final filtered = base
        .where((m) => m.competition.toLowerCase().contains(needle))
        .toList();
    return filtered.isEmpty ? base : filtered;
  }

  @override
  Widget build(BuildContext context) {
    final isHomeSettled = widget.isHomeSettled;
    final isHomeDaylight = widget.isHomeDaylight;
    final match = widget.match;
    final allMatches = widget.matches.isNotEmpty ? widget.matches : [match];
    final filteredMatches = _filteredMatches(allMatches);
    final Animation<double> anim =
        widget.introAnimation ??
        AlwaysStoppedAnimation<double>(widget.progress);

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
        ? Color.lerp(match.venueAccentColor, const Color(0xFF0F172A), 0.18)!
        : match.venueAccentColor;
    final List<BoxShadow>? pillShadow = isHomeDaylight
        ? const [
            BoxShadow(
              color: Color(0x1A0F172A),
              blurRadius: 10,
              offset: Offset(0, 3),
            ),
          ]
        : null;

    final String heroHeadline = switch (match.stadiumId) {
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
                '${match.venueCity.toUpperCase()} • INDONESIA',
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
                match.stadiumName,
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
        onPressed: widget.onSkip,
        child: const Text(
          'Skip >',
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
      ),
    );

    final Widget headerChild = SafeArea(
      bottom: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: InkWell(
                    key: const ValueKey('open_venue_picker_button'),
                    onTap: widget.onOpenVenuePicker,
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
                          color: match.venueAccentColor.withValues(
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
                              '${match.venueShortCode} • ${match.venueCity}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: pillText,
                              ),
                            ),
                          ),
                          if (widget.onOpenVenuePicker != null) ...[
                            const SizedBox(width: 2),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 15,
                              color: pillMutedText,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.onOpenMyTickets != null) ...[
                      InkWell(
                        key: const ValueKey('home_my_tickets_button'),
                        onTap: widget.onOpenMyTickets,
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
                              color: widget.myOrdersCount > 0
                                  ? AppTheme.primary.withValues(alpha: 0.65)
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
                                color: widget.myOrdersCount > 0
                                    ? (isHomeDaylight
                                          ? const Color(0xFF059669)
                                          : AppTheme.primary)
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
                              if (widget.myOrdersCount > 0) ...[
                                const SizedBox(width: 5),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5.5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primary,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '${widget.myOrdersCount}',
                                    style: const TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.black,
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
                      onTap: widget.onToggleDayNight,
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
                          isHomeDaylight
                              ? Icons.nightlight_round
                              : Icons.wb_sunny,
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
          if (widget.venues.isNotEmpty) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  _VenueSelectorChip(
                    chipKey: const ValueKey('venue_selector_all'),
                    label: 'Semua Stadion (${allMatches.length})',
                    accentColor: AppTheme.accent,
                    selected: widget.selectedVenueId == null,
                    isDaylight: isHomeDaylight,
                    onTap: () {
                      setState(() => _selectedFilter = 'Semua');
                      widget.onSelectVenue?.call(null);
                    },
                  ),
                  ...widget.venues.map((venue) {
                    final matchCount = allMatches
                        .where((m) => m.stadiumId == venue.id)
                        .length;
                    return Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: _VenueSelectorChip(
                        chipKey: ValueKey('venue_selector_${venue.id}'),
                        label:
                            '${venue.shortCode} • ${venue.city} ($matchCount)',
                        accentColor: venue.accentColor,
                        selected: widget.selectedVenueId == venue.id,
                        isDaylight: isHomeDaylight,
                        onTap: () {
                          setState(() => _selectedFilter = 'Semua');
                          widget.onSelectVenue?.call(venue.id);
                        },
                      ),
                    );
                  }),
                ],
              ),
            ),
          ],
        ],
      ),
    );

    final Widget sheetChild = RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: Colors.white),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.24),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Upcoming matches',
                    style: TextStyle(
                      fontSize: 18.5,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F172A),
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
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: Text(
                    '${filteredMatches.length} Laga',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1D4ED8),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            const Text(
              'Pilih pertandingan untuk melihat ketersediaan kursi dalam 3D.',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
            ),
            if (allMatches.length > 1) ...[
              const SizedBox(height: 9),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _filters.map((filter) {
                    final selected = _selectedFilter == filter;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InkWell(
                        key: ValueKey('match_filter_$filter'),
                        onTap: () => setState(() => _selectedFilter = filter),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: selected
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFCBD5E1),
                            ),
                          ),
                          child: Text(
                            filter,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: selected
                                  ? Colors.white
                                  : const Color(0xFF334155),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 222),
              child: ListView.separated(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: filteredMatches.length,
                separatorBuilder: (_, __) => const SizedBox(height: 9),
                itemBuilder: (context, index) {
                  final item = filteredMatches[index];
                  final itemMinPrice = item.minPriceIdr ?? widget.minPriceIdr;
                  final isPrimaryCta = item.id == allMatches.first.id;
                  return Container(
                    key: ValueKey('match_card_${item.id}'),
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: item.id == match.id
                            ? const Color(0xFF93C5FD)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: Color(0xFF10B981),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                widget.selectedVenueId == null
                                    ? '${item.venueShortCode} • ${item.competition}'
                                    : item.competition,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF475569),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: const Color(0xFFBFDBFE),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.schedule_rounded,
                                    size: 10.5,
                                    color: Color(0xFF1D4ED8),
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    item.kickoffLabel,
                                    style: const TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1D4ED8),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${item.stadiumName} (${item.venueCity})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              item.countdownLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF059669),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  _CircleTeamPill(
                                    label: TeamVisualHelper.code(item.homeTeam),
                                    color: TeamVisualHelper.color(
                                      item.homeTeam,
                                    ),
                                    size: 32,
                                  ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        item.homeTeam,
                                        maxLines: 1,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF0F172A),
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              margin: const EdgeInsets.symmetric(horizontal: 5),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE2E8F0),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Text(
                                'VS',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF475569),
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Flexible(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerRight,
                                      child: Text(
                                        item.awayTeam,
                                        maxLines: 1,
                                        textAlign: TextAlign.right,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF0F172A),
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  _CircleTeamPill(
                                    label: TeamVisualHelper.code(item.awayTeam),
                                    color: TeamVisualHelper.color(
                                      item.awayTeam,
                                    ),
                                    size: 32,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        const Divider(
                          height: 1,
                          thickness: 1,
                          color: Color(0xFFE2E8F0),
                        ),
                        const SizedBox(height: 9),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.availableSeatsTotal != null
                                        ? 'Harga mulai • ${item.availableSeatsTotal} kursi'
                                        : 'Harga mulai',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: Color(0xFF64748B),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    _formatMinPrice(itemMinPrice),
                                    style: const TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            FilledButton(
                              key: isPrimaryCta
                                  ? const ValueKey('choose_seats_button')
                                  : ValueKey('choose_seats_${item.id}'),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF1D4ED8),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 15,
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: () {
                                if (widget.onChooseMatch != null) {
                                  widget.onChooseMatch!(item);
                                } else {
                                  widget.onChooseSeats();
                                }
                              },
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
                  );
                },
              ),
            ),
            const SizedBox(height: 7),
            const Center(
              child: Text(
                'Multi-Stadion Indonesia • 3D Interactive Map',
                style: TextStyle(fontSize: 10, color: Color(0xFF64748B)),
              ),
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
  final double size;

  const _CircleTeamPill({
    required this.label,
    required this.color,
    this.size = 38,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        shape: BoxShape.circle,
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w900,
        ).copyWith(color: color),
      ),
    );
  }
}

class _VenueSelectorChip extends StatelessWidget {
  final Key? chipKey;
  final String label;
  final Color accentColor;
  final bool selected;
  final bool isDaylight;
  final VoidCallback onTap;

  const _VenueSelectorChip({
    this.chipKey,
    required this.label,
    required this.accentColor,
    required this.selected,
    required this.isDaylight,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color chipBg = selected
        ? Color.alphaBlend(
            accentColor.withValues(alpha: isDaylight ? 0.16 : 0.22),
            isDaylight
                ? Colors.white
                : const Color(0xFF0F172A).withValues(alpha: 0.86),
          )
        : (isDaylight
              ? Colors.white.withValues(alpha: 0.92)
              : const Color(0xFF0F172A).withValues(alpha: 0.82));
    final Color chipBorder = selected
        ? accentColor
        : (isDaylight
              ? const Color(0xFFCBD5E1)
              : Colors.white.withValues(alpha: 0.16));
    final Color chipTextColor = isDaylight
        ? (selected ? const Color(0xFF0F172A) : const Color(0xFF334155))
        : (selected ? Colors.white : const Color(0xFFCBD5E1));

    return InkWell(
      key: chipKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: chipBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: chipBorder, width: selected ? 1.4 : 1.0),
          boxShadow: isDaylight
              ? const [
                  BoxShadow(
                    color: Color(0x140F172A),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: accentColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: chipTextColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
