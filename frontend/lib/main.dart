import 'package:flutter/material.dart';
import 'core/theme/app_theme.dart';
import 'features/seat_booking/presentation/pages/seat_booking_page.dart';

void main() {
  runApp(const StadiumSeat3DApp());
}

class StadiumSeat3DApp extends StatelessWidget {
  final bool enablePersistence;
  final String? sessionStorageKey;
  final bool autoConnect;

  const StadiumSeat3DApp({
    super.key,
    this.enablePersistence = true,
    this.sessionStorageKey,
    this.autoConnect = true,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Stadium Seat 3D POV',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: SeatBookingPage(
        enablePersistence: enablePersistence,
        sessionStorageKey: sessionStorageKey,
        autoConnect: autoConnect,
      ),
    );
  }
}
