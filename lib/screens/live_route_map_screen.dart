import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../widgets/live_route_map_widget.dart';
import '../services/waypoint_service.dart';

class LiveRouteMapScreen extends StatelessWidget {
  final Position? currentPosition;
  final List<LatLng> routePoints;
  final bool isTripActive;
  final double currentSpeedKmh;
  final double speedLimitKmh;
  final double totalDistanceMeters;
  final int secondsElapsed;
  final VoidCallback onToggleTrip;
  final MapWaypoint? targetWaypoint;
  final VoidCallback? onClearWaypoint;

  const LiveRouteMapScreen({
    super.key,
    required this.currentPosition,
    required this.routePoints,
    required this.isTripActive,
    required this.currentSpeedKmh,
    required this.speedLimitKmh,
    required this.totalDistanceMeters,
    required this.secondsElapsed,
    required this.onToggleTrip,
    this.targetWaypoint,
    this.onClearWaypoint,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF060B18),
      body: SafeArea(
        child: Column(
          children: [
            // Top Nav Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 8.0),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF0D1E36),
                        border: Border.all(
                          color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
                        ),
                      ),
                      child: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        color: Color(0xFF00E5FF),
                        size: 18,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Live Route Navigation',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        'Real-time GPS Tracking',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF8FA0B8),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D1E36),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isTripActive ? const Color(0xFF00E676) : Colors.white24,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isTripActive ? const Color(0xFF00E676) : const Color(0xFFFF5252),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isTripActive ? 'Recording' : 'Standby',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isTripActive ? const Color(0xFF00E676) : Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Map Area (Expanded)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: LiveRouteMapWidget(
                  currentPosition: currentPosition,
                  routePoints: routePoints,
                  isTripActive: isTripActive,
                  currentSpeedKmh: currentSpeedKmh,
                  speedLimitKmh: speedLimitKmh,
                  totalDistanceMeters: totalDistanceMeters,
                  secondsElapsed: secondsElapsed,
                  isFullscreen: true,
                  targetWaypoint: targetWaypoint,
                  onClearWaypoint: onClearWaypoint,
                ),
              ),
            ),

            // Bottom Trip Control Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: onToggleTrip,
                      child: Container(
                        height: 52,
                        decoration: BoxDecoration(
                          gradient: isTripActive
                              ? const LinearGradient(
                                  colors: [Color(0xFFFF2A55), Color(0xFFFF5252)],
                                )
                              : const LinearGradient(
                                  colors: [Color(0xFF00F5FF), Color(0xFF00A3FF)],
                                ),
                          borderRadius: BorderRadius.circular(26),
                          boxShadow: [
                            BoxShadow(
                              color: (isTripActive ? const Color(0xFFFF2A55) : const Color(0xFF00E5FF))
                                  .withValues(alpha: 0.4),
                              blurRadius: 14,
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              isTripActive ? Icons.stop_rounded : Icons.play_arrow_rounded,
                              color: Colors.black,
                              size: 24,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              isTripActive ? 'Stop Trip' : 'Start Trip',
                              style: const TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

