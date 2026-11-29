import 'package:flutter/material.dart';
import 'core/theme/app_theme.dart';
import 'features/seat_booking/presentation/pages/seat_booking_page.dart';

void main() {
  runApp(const StadiumSeat3DApp());
}

class StadiumSeat3DApp extends StatefulWidget {
  final bool enablePersistence;
  final String? sessionStorageKey;
  final bool autoConnect;
  final bool initialDaylight;

  const StadiumSeat3DApp({
    super.key,
    this.enablePersistence = true,
    this.sessionStorageKey,
    this.autoConnect = true,
    this.initialDaylight = true,
  });

  @override
  State<StadiumSeat3DApp> createState() => _StadiumSeat3DAppState();
}

class _StadiumSeat3DAppState extends State<StadiumSeat3DApp> {
  late bool _isDaylight;

  @override
  void initState() {
    super.initState();
    _isDaylight = widget.initialDaylight;
  }

  void _setDaylight(bool value) {
    if (_isDaylight == value) return;
    setState(() => _isDaylight = value);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Stadium Seat 3D POV',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: _isDaylight ? ThemeMode.light : ThemeMode.dark,
      home: SeatBookingPage(
        enablePersistence: widget.enablePersistence,
        sessionStorageKey: widget.sessionStorageKey,
        autoConnect: widget.autoConnect,
        isDaylight: _isDaylight,
        onDaylightChanged: _setDaylight,
      ),
    );
  }
}
