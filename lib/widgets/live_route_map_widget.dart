import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import '../services/waypoint_service.dart';

enum MapTileTheme { darkCyber, openStreetMap }

class LiveRouteMapWidget extends StatefulWidget {
  final Position? currentPosition;
  final List<LatLng> routePoints;
  final bool isTripActive;
  final double currentSpeedKmh;
  final double speedLimitKmh;
  final double totalDistanceMeters;
  final int secondsElapsed;
  final VoidCallback? onToggleFullscreen;
  final bool isFullscreen;
  final MapWaypoint? targetWaypoint;
  final VoidCallback? onClearWaypoint;

  const LiveRouteMapWidget({
    super.key,
    required this.currentPosition,
    required this.routePoints,
    required this.isTripActive,
    required this.currentSpeedKmh,
    required this.speedLimitKmh,
    required this.totalDistanceMeters,
    required this.secondsElapsed,
    this.onToggleFullscreen,
    this.isFullscreen = false,
    this.targetWaypoint,
    this.onClearWaypoint,
  });

  @override
  State<LiveRouteMapWidget> createState() => _LiveRouteMapWidgetState();
}

class _LiveRouteMapWidgetState extends State<LiveRouteMapWidget>
    with SingleTickerProviderStateMixin {
  late final MapController _mapController;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  bool _autoFollow = true;
  MapTileTheme _tileTheme = MapTileTheme.darkCyber;

  static const LatLng _fallbackLocation = LatLng(30.7333, 76.7794); // Chandigarh default

  @override
  void initState() {
    super.initState();
    _mapController = MapController();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.85, end: 1.25).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    WaypointService.addListener(_onWaypointChanged);
  }

  void _onWaypointChanged() {
    if (mounted) setState(() {});
    _panToWaypointIfNeeded();
  }

  void _panToWaypointIfNeeded() {
    final wp = widget.targetWaypoint ?? WaypointService.activeWaypoint;
    if (wp != null) {
      try {
        _mapController.move(wp.position, 15.5);
      } catch (_) {}
    }
  }

  @override
  void didUpdateWidget(covariant LiveRouteMapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.targetWaypoint != oldWidget.targetWaypoint && widget.targetWaypoint != null) {
      _panToWaypointIfNeeded();
    }

    if (widget.currentPosition != null && _autoFollow) {
      final newPos = LatLng(
        widget.currentPosition!.latitude,
        widget.currentPosition!.longitude,
      );

      // Smoothly pan map to new user position
      try {
        final currentZoom = _mapController.camera.zoom;
        _mapController.move(newPos, currentZoom);
      } catch (_) {
        // In case controller isn't ready on frame 0
      }
    }
  }

  @override
  void dispose() {
    WaypointService.removeListener(_onWaypointChanged);
    _pulseController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _recenterOnUser() {
    if (widget.currentPosition != null) {
      final userPos = LatLng(
        widget.currentPosition!.latitude,
        widget.currentPosition!.longitude,
      );
      setState(() {
        _autoFollow = true;
      });
      _mapController.move(userPos, 16.5);
    }
  }

  void _zoomIn() {
    final currentZoom = _mapController.camera.zoom;
    if (currentZoom < 18.5) {
      _mapController.move(_mapController.camera.center, currentZoom + 1.0);
    }
  }

  void _zoomOut() {
    final currentZoom = _mapController.camera.zoom;
    if (currentZoom > 4.0) {
      _mapController.move(_mapController.camera.center, currentZoom - 1.0);
    }
  }

  void _toggleMapTheme() {
    setState(() {
      _tileTheme = _tileTheme == MapTileTheme.darkCyber
          ? MapTileTheme.openStreetMap
          : MapTileTheme.darkCyber;
    });
  }

  String _formatDuration(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final activeWp = widget.targetWaypoint ?? WaypointService.activeWaypoint;
    final currentPos = widget.currentPosition;
    final userCenter = currentPos != null
        ? LatLng(currentPos.latitude, currentPos.longitude)
        : (widget.routePoints.isNotEmpty ? widget.routePoints.last : _fallbackLocation);

    final bool isOverspeed = widget.currentSpeedKmh >= widget.speedLimitKmh && widget.speedLimitKmh > 0;

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.isFullscreen ? 0 : 22),
      child: Stack(
        children: [
          // 1. FlutterMap Core View
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: userCenter,
              initialZoom: 16.5,
              minZoom: 3.0,
              maxZoom: 19.0,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all,
              ),
              onPositionChanged: (MapCamera camera, bool hasGesture) {
                if (hasGesture && _autoFollow) {
                  setState(() {
                    _autoFollow = false;
                  });
                }
              },
            ),
            children: [
              // 100% Free OpenStreetMap Tile Layer (No API Key Required)
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.dhapp',
                tileBuilder: _tileTheme == MapTileTheme.darkCyber
                    ? darkModeTileBuilder
                    : null,
                maxZoom: 19,
              ),

              // Polyline Layer for Driven Route Path
              if (widget.routePoints.length >= 2) ...[
                // Outer Cyan Glow
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: widget.routePoints,
                      strokeWidth: 8.0,
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.35),
                      strokeCap: StrokeCap.round,
                      strokeJoin: StrokeJoin.round,
                    ),
                  ],
                ),
                // Inner Solid High-Tech Route Line
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: widget.routePoints,
                      strokeWidth: 3.5,
                      color: const Color(0xFF00E5FF),
                      strokeCap: StrokeCap.round,
                      strokeJoin: StrokeJoin.round,
                    ),
                  ],
                ),
              ],

              // Waypoint Navigation Route Line (In-App DriveIQ Waypoint)
              if (activeWp != null && (currentPos != null || widget.routePoints.isNotEmpty)) ...[
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: [
                        currentPos != null
                            ? LatLng(currentPos.latitude, currentPos.longitude)
                            : widget.routePoints.last,
                        activeWp.position,
                      ],
                      strokeWidth: 6.0,
                      color: activeWp.color.withValues(alpha: 0.35),
                      strokeCap: StrokeCap.round,
                    ),
                    Polyline(
                      points: [
                        currentPos != null
                            ? LatLng(currentPos.latitude, currentPos.longitude)
                            : widget.routePoints.last,
                        activeWp.position,
                      ],
                      strokeWidth: 3.2,
                      color: activeWp.color,
                      strokeCap: StrokeCap.round,
                    ),
                  ],
                ),
              ],

              // Accuracy & Pulse Circle around User
              if (currentPos != null)
                CircleLayer(
                  circles: [
                    CircleMarker(
                      point: LatLng(currentPos.latitude, currentPos.longitude),
                      radius: 26,
                      useRadiusInMeter: false,
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.18),
                      borderColor: const Color(0xFF00E5FF).withValues(alpha: 0.45),
                      borderStrokeWidth: 1.5,
                    ),
                  ],
                ),

              // Markers Layer: Start Point & Live Animated User Cursor
              MarkerLayer(
                markers: [
                  // Start Pin (if trip active and start recorded)
                  if (widget.isTripActive && widget.routePoints.isNotEmpty)
                    Marker(
                      point: widget.routePoints.first,
                      width: 32,
                      height: 32,
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF00E676),
                          border: Border.all(color: Colors.white, width: 2),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF00E676).withValues(alpha: 0.6),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.flag_rounded,
                          color: Colors.black,
                          size: 16,
                        ),
                      ),
                    ),

                  // Current Live User Position Marker
                  if (currentPos != null)
                    Marker(
                      point: LatLng(currentPos.latitude, currentPos.longitude),
                      width: 50,
                      height: 50,
                      child: AnimatedBuilder(
                        animation: _pulseAnimation,
                        builder: (context, child) {
                          final headingRad = (currentPos.heading >= 0)
                              ? (currentPos.heading * math.pi / 180)
                              : 0.0;

                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              // Pulsing Neon Halo Ring
                              Transform.scale(
                                scale: _pulseAnimation.value,
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: const Color(0xFF00E5FF).withValues(alpha: 0.22),
                                    border: Border.all(
                                      color: const Color(0xFF00E5FF).withValues(alpha: 0.6),
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),

                              // Inner Glowing Vehicle Arrow
                              Transform.rotate(
                                angle: headingRad,
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: const LinearGradient(
                                      colors: [Color(0xFF00E5FF), Color(0xFF0077FE)],
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(0xFF00E5FF).withValues(alpha: 0.8),
                                        blurRadius: 10,
                                        spreadRadius: 1,
                                      ),
                                    ],
                                  ),
                                  child: const Icon(
                                    Icons.navigation,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),

                  // Target Waypoint Marker (Home / Nearest Petrol Pump)
                  if (activeWp != null)
                    Marker(
                      point: activeWp.position,
                      width: 52,
                      height: 52,
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: activeWp.color,
                          border: Border.all(color: Colors.white, width: 2),
                          boxShadow: [
                            BoxShadow(
                              color: activeWp.color.withValues(alpha: 0.8),
                              blurRadius: 14,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: Icon(
                          activeWp.icon,
                          color: Colors.black,
                          size: 24,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),

          // 2. Cyber Neon Border Overlay
          if (!widget.isFullscreen)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.45),
                      width: 1.6,
                    ),
                  ),
                ),
              ),
            ),

          // 3. Top-Left HUD: Live Speed & Overspeed Warning
          Positioned(
            top: 14,
            left: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF0A1526).withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isOverspeed
                      ? const Color(0xFFFF2A55)
                      : const Color(0xFF00E5FF).withValues(alpha: 0.6),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: (isOverspeed ? const Color(0xFFFF2A55) : const Color(0xFF00E5FF))
                        .withValues(alpha: 0.3),
                    blurRadius: 12,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.speed_rounded,
                    color: isOverspeed ? const Color(0xFFFF2A55) : const Color(0xFF00E5FF),
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${widget.currentSpeedKmh.toStringAsFixed(0)} km/h',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: isOverspeed ? const Color(0xFFFF2A55) : Colors.white,
                    ),
                  ),
                  if (isOverspeed) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF2A55),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'LIMIT',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // 4. Top-Right HUD: Trip Distance & Duration
          Positioned(
            top: 14,
            right: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF0A1526).withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFF00E5FF).withValues(alpha: 0.35),
                  width: 1.2,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.route_rounded,
                    color: Color(0xFF00E676),
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${(widget.totalDistanceMeters / 1000).toStringAsFixed(1)} km',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    width: 1,
                    height: 14,
                    color: Colors.white24,
                  ),
                  const SizedBox(width: 10),
                  const Icon(
                    Icons.timer_outlined,
                    color: Color(0xFF00E5FF),
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _formatDuration(widget.secondsElapsed),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 4b. In-App Waypoint Guidance Banner (DriveIQ Navigation)
          if (activeWp != null)
            Positioned(
              top: widget.isFullscreen ? 68 : 62,
              left: 14,
              right: 14,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0A1526).withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: activeWp.color, width: 1.5),
                  boxShadow: [
                    BoxShadow(
                      color: activeWp.color.withValues(alpha: 0.35),
                      blurRadius: 14,
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: activeWp.color.withValues(alpha: 0.2),
                      ),
                      child: Icon(activeWp.icon, color: activeWp.color, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Waypoint: ${activeWp.title}',
                            style: TextStyle(
                              color: activeWp.color,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${WaypointService.formatDistance(currentPos != null ? (Geolocator.distanceBetween(currentPos.latitude, currentPos.longitude, activeWp.position.latitude, activeWp.position.longitude) / 1000.0) : activeWp.distanceKm)} away • Active In-App Route',
                            style: const TextStyle(color: Color(0xFF8FA0B8), fontSize: 11),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: () {
                        WaypointService.clearWaypoint();
                        widget.onClearWaypoint?.call();
                        setState(() {});
                      },
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white12,
                        ),
                        child: const Icon(Icons.close_rounded, color: Colors.white70, size: 16),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // 5. Bottom-Left Live Status Badge
          Positioned(
            bottom: 14,
            left: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF0A1526).withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: currentPos != null
                      ? const Color(0xFF00E676).withValues(alpha: 0.6)
                      : Colors.orangeAccent.withValues(alpha: 0.6),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: currentPos != null ? const Color(0xFF00E676) : Colors.orangeAccent,
                      boxShadow: [
                        BoxShadow(
                          color: (currentPos != null ? const Color(0xFF00E676) : Colors.orangeAccent)
                              .withValues(alpha: 0.7),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    currentPos != null
                        ? (_autoFollow ? 'Tracking Live GPS' : 'Free Explore')
                        : 'Locating...',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: currentPos != null ? Colors.white : Colors.orangeAccent,
                    ),
                  ),
                  if (currentPos != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      '(${currentPos.latitude.toStringAsFixed(3)}, ${currentPos.longitude.toStringAsFixed(3)})',
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF8FA0B8),
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // 6. Bottom-Right Floating Controls (Recenter, Zoom, Style, Fullscreen)
          Positioned(
            bottom: 14,
            right: 14,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Recenter / Follow GPS Button
                _buildMapControlBtn(
                  icon: _autoFollow ? Icons.my_location_rounded : Icons.location_searching_rounded,
                  color: _autoFollow ? const Color(0xFF00E5FF) : Colors.white70,
                  isActive: _autoFollow,
                  onTap: _recenterOnUser,
                  tooltip: 'Recenter on My Location',
                ),
                const SizedBox(height: 8),

                // Zoom In
                _buildMapControlBtn(
                  icon: Icons.add_rounded,
                  color: Colors.white,
                  onTap: _zoomIn,
                  tooltip: 'Zoom In',
                ),
                const SizedBox(height: 6),

                // Zoom Out
                _buildMapControlBtn(
                  icon: Icons.remove_rounded,
                  color: Colors.white,
                  onTap: _zoomOut,
                  tooltip: 'Zoom Out',
                ),
                const SizedBox(height: 8),

                // Map Theme Toggle (Dark Cyber vs OpenStreetMap)
                _buildMapControlBtn(
                  icon: _tileTheme == MapTileTheme.darkCyber
                      ? Icons.dark_mode_rounded
                      : Icons.wb_sunny_rounded,
                  color: _tileTheme == MapTileTheme.darkCyber
                      ? const Color(0xFF00E5FF)
                      : Colors.amberAccent,
                  onTap: _toggleMapTheme,
                  tooltip: 'Switch Map Style',
                ),

                // Fullscreen Toggle (if callback provided)
                if (widget.onToggleFullscreen != null) ...[
                  const SizedBox(height: 8),
                  _buildMapControlBtn(
                    icon: widget.isFullscreen
                        ? Icons.fullscreen_exit_rounded
                        : Icons.fullscreen_rounded,
                    color: Colors.white,
                    onTap: widget.onToggleFullscreen!,
                    tooltip: widget.isFullscreen ? 'Exit Fullscreen' : 'Fullscreen Map',
                  ),
                ],
              ],
            ),
          ),

          // 7. GPS Searching Overlay (if position not yet acquired)
          if (currentPos == null)
            Positioned.fill(
              child: Container(
                color: const Color(0xFF060B18).withValues(alpha: 0.75),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF00E5FF).withValues(alpha: 0.15),
                          border: Border.all(
                            color: const Color(0xFF00E5FF),
                            width: 1.5,
                          ),
                        ),
                        child: const Center(
                          child: CircularProgressIndicator(
                            color: Color(0xFF00E5FF),
                            strokeWidth: 2.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Acquiring Live GPS Signal...',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Please ensure GPS is enabled on your device.',
                        style: TextStyle(
                          color: Color(0xFF8FA0B8),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMapControlBtn({
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    bool isActive = false,
    String? tooltip,
  }) {
    return Tooltip(
      message: tooltip ?? '',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF0D1E36).withValues(alpha: 0.9),
            border: Border.all(
              color: isActive
                  ? const Color(0xFF00E5FF)
                  : const Color(0xFF00E5FF).withValues(alpha: 0.35),
              width: isActive ? 1.8 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: (isActive ? const Color(0xFF00E5FF) : Colors.black)
                    .withValues(alpha: isActive ? 0.4 : 0.25),
                blurRadius: 8,
              ),
            ],
          ),
          child: Icon(icon, color: color, size: 20),
        ),
      ),
    );
  }
}

