import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

class WindshieldHudScreen extends StatefulWidget {
  final double initialSpeedKmh;
  final double speedLimitKmh;
  final bool isTripActive;
  final double totalDistanceMeters;
  final int secondsElapsed;
  final Position? initialPosition;
  final VoidCallback? onToggleTrip;

  const WindshieldHudScreen({
    super.key,
    required this.initialSpeedKmh,
    required this.speedLimitKmh,
    required this.isTripActive,
    required this.totalDistanceMeters,
    required this.secondsElapsed,
    this.initialPosition,
    this.onToggleTrip,
  });

  @override
  State<WindshieldHudScreen> createState() => _WindshieldHudScreenState();
}

class _WindshieldHudScreenState extends State<WindshieldHudScreen>
    with SingleTickerProviderStateMixin {
  late double _currentSpeedKmh;
  late double _speedLimitKmh;
  late bool _isTripActive;
  late double _totalDistanceMeters;
  late int _secondsElapsed;
  Position? _currentPosition;

  // Mirror & Optics Settings
  bool _isMirrored = true; // Default to mirrored for windshield reflection
  bool _isVerticalFlip = true; // Matrix4.rotationX(pi) for dashboard forward reflection
  bool _isHighLuminescence = true; // Extra bright neon glow for dark windshields
  bool _showControls = true;

  Timer? _hideControlsTimer;
  Timer? _tripTimer;
  StreamSubscription<Position>? _positionSubscription;

  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  // Active Hazard Notice (can be triggered by service or test)
  String? _activeHazardMessage;
  final IconData _activeHazardIcon = Icons.warning_amber_rounded;

  @override
  void initState() {
    super.initState();
    _currentSpeedKmh = widget.initialSpeedKmh;
    _speedLimitKmh = widget.speedLimitKmh;
    _isTripActive = widget.isTripActive;
    _totalDistanceMeters = widget.totalDistanceMeters;
    _secondsElapsed = widget.secondsElapsed;
    _currentPosition = widget.initialPosition;

    // Enter immersive sticky full screen (hides system & navigation bars for OLED pure black)
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.95, end: 1.05).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _startLocationUpdates();
    _startHideControlsTimer();

    if (_isTripActive) {
      _tripTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() {
            _secondsElapsed++;
          });
        }
      });
    }
  }

  void _startLocationUpdates() {
    const LocationSettings locationSettings = LocationSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 2,
    );

    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen((Position position) {
      if (!mounted) return;

      double rawSpeedKmh = position.speed < 0 ? 0.0 : (position.speed * 3.6);
      double filteredSpeedKmh = rawSpeedKmh < 2.5 ? 0.0 : rawSpeedKmh;

      if (_isTripActive && _currentPosition != null) {
        double deltaMeters = Geolocator.distanceBetween(
          _currentPosition!.latitude,
          _currentPosition!.longitude,
          position.latitude,
          position.longitude,
        );

        if (filteredSpeedKmh >= 2.5 && deltaMeters >= 3.0) {
          _totalDistanceMeters += deltaMeters;
        }
      }

      setState(() {
        _currentPosition = position;
        _currentSpeedKmh = _isTripActive ? filteredSpeedKmh : 0.0;
      });
    });
  }

  void _startHideControlsTimer() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _showControls) {
        setState(() {
          _showControls = false;
        });
      }
    });
  }

  void _onScreenTapped() {
    setState(() {
      _showControls = !_showControls;
    });
    if (_showControls) {
      _startHideControlsTimer();
    }
  }

  void _handleTripToggle() {
    widget.onToggleTrip?.call();
    setState(() {
      _isTripActive = !_isTripActive;
      if (_isTripActive) {
        _tripTimer?.cancel();
        _tripTimer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) setState(() => _secondsElapsed++);
        });
      } else {
        _tripTimer?.cancel();
        _currentSpeedKmh = 0.0;
      }
    });
    _startHideControlsTimer();
  }

  String _getHeadingCardinal(double? heading) {
    if (heading == null || heading < 0) return 'N 0°';
    const directions = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    final index = ((heading + 22.5) % 360 ~/ 45);
    return '${directions[index]} ${heading.toInt()}°';
  }

  String _formatDuration(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _hideControlsTimer?.cancel();
    _tripTimer?.cancel();
    _positionSubscription?.cancel();
    _pulseController.dispose();
    // Restore normal system overlays upon exit
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isOverspeed = _currentSpeedKmh >= _speedLimitKmh && _speedLimitKmh > 0;
    final Color primaryNeon = isOverspeed ? const Color(0xFFFF2A55) : const Color(0xFF00E5FF);
    final headingText = _getHeadingCardinal(_currentPosition?.heading);

    // Matrix Transformation for Windshield Glass Reflection
    final Matrix4 reflectionMatrix = _isMirrored
        ? (_isVerticalFlip ? Matrix4.rotationX(math.pi) : Matrix4.rotationY(math.pi))
        : Matrix4.identity();

    return Scaffold(
      backgroundColor: Colors.black, // Pure pitch black (OLED zero light emission)
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _onScreenTapped,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 1. MAIN HUD TELEMETRY CANVAS (Subject to Reflection Transform)
            Center(
              child: Transform(
                alignment: Alignment.center,
                transform: reflectionMatrix,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // --- TOP TELEMETRY STRIP (Heading, Limit, Status) ---
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          // Compass Heading Indicator
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.black,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: const Color(0xFF00E5FF).withValues(alpha: 0.5),
                                width: 1.5,
                              ),
                              boxShadow: _isHighLuminescence
                                  ? [
                                      BoxShadow(
                                        color: const Color(0xFF00E5FF).withValues(alpha: 0.35),
                                        blurRadius: 12,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.navigation_rounded,
                                  color: Color(0xFF00E5FF),
                                  size: 16,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  headingText,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Speed Limit Badge
                          Container(
                            width: 62,
                            height: 62,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black,
                              border: Border.all(
                                color: isOverspeed ? const Color(0xFFFF2A55) : const Color(0xFFFF1744),
                                width: 4.0,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: (isOverspeed ? const Color(0xFFFF2A55) : const Color(0xFFFF1744))
                                      .withValues(alpha: 0.5),
                                  blurRadius: 14,
                                ),
                              ],
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '${_speedLimitKmh.toInt()}',
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                    height: 1.0,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                const Text(
                                  'LIMIT',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white70,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Trip Recording Badge
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.black,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: _isTripActive
                                    ? const Color(0xFF00E676)
                                    : const Color(0xFF8FA0B8).withValues(alpha: 0.4),
                                width: 1.5,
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
                                    color: _isTripActive ? const Color(0xFF00E676) : Colors.grey,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _isTripActive ? 'REC' : 'STANDBY',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: _isTripActive ? const Color(0xFF00E676) : Colors.grey,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      const Spacer(flex: 2),

                      // --- ULTRA-LARGE SPEEDOMETER DIGITS ---
                      AnimatedBuilder(
                        animation: _pulseAnimation,
                        builder: (context, child) {
                          final scale = isOverspeed ? _pulseAnimation.value : 1.0;
                          return Transform.scale(
                            scale: scale,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _currentSpeedKmh.toStringAsFixed(0),
                                  style: TextStyle(
                                    fontSize: 140,
                                    fontWeight: FontWeight.w900,
                                    height: 0.9,
                                    fontFamily: 'monospace',
                                    color: primaryNeon,
                                    shadows: [
                                      Shadow(
                                        color: primaryNeon.withValues(
                                          alpha: _isHighLuminescence ? 0.9 : 0.5,
                                        ),
                                        blurRadius: _isHighLuminescence ? 36 : 18,
                                      ),
                                      if (_isHighLuminescence)
                                        Shadow(
                                          color: primaryNeon.withValues(alpha: 0.6),
                                          blurRadius: 60,
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      isOverspeed ? 'OVERSPEED WARNING' : 'KM/H',
                                      style: TextStyle(
                                        fontSize: isOverspeed ? 16 : 18,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 3.0,
                                        color: primaryNeon,
                                        shadows: [
                                          Shadow(
                                            color: primaryNeon.withValues(alpha: 0.7),
                                            blurRadius: 12,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),

                      const Spacer(flex: 2),

                      // --- HAZARD ALERT BANNER (If Active) ---
                      if (_activeHazardMessage != null)
                        Container(
                          margin: const EdgeInsets.symmetric(vertical: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.black,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: const Color(0xFFFF2A55),
                              width: 2.0,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFFF2A55).withValues(alpha: 0.5),
                                blurRadius: 18,
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _activeHazardIcon,
                                color: const Color(0xFFFF2A55),
                                size: 24,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                _activeHazardMessage!,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 14,
                                  letterSpacing: 1.0,
                                ),
                              ),
                            ],
                          ),
                        ),

                      // --- MINIMALIST BOTTOM TELEMETRY (Distance & Duration) ---
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _buildMinimalStat(
                            label: 'DISTANCE',
                            value: '${(_totalDistanceMeters / 1000).toStringAsFixed(1)} KM',
                            color: const Color(0xFF00E676),
                          ),
                          Container(
                            width: 1.5,
                            height: 24,
                            color: Colors.white24,
                          ),
                          _buildMinimalStat(
                            label: 'TIME',
                            value: _formatDuration(_secondsElapsed),
                            color: const Color(0xFF00E5FF),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
            ),

            // 2. HUD CONTROL PILLS OVERLAY (Not Mirrored, Auto-Fading)
            AnimatedOpacity(
              opacity: _showControls ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 300),
              child: IgnorePointer(
                ignoring: !_showControls,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 10.0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // Top Bar: Exit Button & Optical Mode Indicator
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            GestureDetector(
                              onTap: () => Navigator.pop(context),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF101B2E).withValues(alpha: 0.9),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: const Color(0xFF00E5FF).withValues(alpha: 0.5),
                                    width: 1.5,
                                  ),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(
                                      Icons.arrow_back_rounded,
                                      color: Color(0xFF00E5FF),
                                      size: 18,
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      'Exit HUD',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFF101B2E).withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: _isMirrored ? const Color(0xFF00E5FF) : Colors.grey,
                                  width: 1.5,
                                ),
                              ),
                              child: Text(
                                _isMirrored ? '🪟 WINDSHIELD REFLECTION ON' : '📱 DIRECT MOUNT',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: _isMirrored ? const Color(0xFF00E5FF) : Colors.white70,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ],
                        ),

                        // Bottom Toolbar: Mirror Toggle, Flip Axis, High Glow, Trip Toggle
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0B1424).withValues(alpha: 0.95),
                            borderRadius: BorderRadius.circular(26),
                            border: Border.all(
                              color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF00E5FF).withValues(alpha: 0.25),
                                blurRadius: 18,
                              ),
                            ],
                          ),
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              // Toggle Mirror Reflection
                              _buildToolbarButton(
                                label: _isMirrored ? 'Mirrored' : 'Normal',
                                icon: Icons.flip_rounded,
                                isActive: _isMirrored,
                                onTap: () {
                                  setState(() => _isMirrored = !_isMirrored);
                                  _startHideControlsTimer();
                                },
                              ),

                              // Toggle Flip Axis (Vertical / Horizontal)
                              if (_isMirrored)
                                _buildToolbarButton(
                                  label: _isVerticalFlip ? 'Vertical' : 'Horizontal',
                                  icon: Icons.screen_rotation_rounded,
                                  isActive: true,
                                  onTap: () {
                                    setState(() => _isVerticalFlip = !_isVerticalFlip);
                                    _startHideControlsTimer();
                                  },
                                ),

                              // High Luminescence Glow Booster
                              _buildToolbarButton(
                                label: _isHighLuminescence ? 'High Glow' : 'Dim',
                                icon: Icons.wb_sunny_rounded,
                                isActive: _isHighLuminescence,
                                onTap: () {
                                  setState(() => _isHighLuminescence = !_isHighLuminescence);
                                  _startHideControlsTimer();
                                },
                              ),

                              // Trip Start/Stop
                              GestureDetector(
                                onTap: _handleTripToggle,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                  decoration: BoxDecoration(
                                    gradient: _isTripActive
                                        ? const LinearGradient(
                                            colors: [Color(0xFFFF2A55), Color(0xFFFF5252)],
                                          )
                                        : const LinearGradient(
                                            colors: [Color(0xFF00E5FF), Color(0xFF0077FE)],
                                          ),
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _isTripActive ? Icons.stop_rounded : Icons.play_arrow_rounded,
                                        color: Colors.black,
                                        size: 16,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        _isTripActive ? 'Stop' : 'Start',
                                        style: const TextStyle(
                                          color: Colors.black,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMinimalStat({
    required String label,
    required String value,
    required Color color,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: Colors.white,
            letterSpacing: 1.0,
            shadows: _isHighLuminescence
                ? [
                    Shadow(
                      color: color.withValues(alpha: 0.6),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: color,
            letterSpacing: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildToolbarButton({
    required String label,
    required IconData icon,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isActive ? const Color(0xFF00E5FF).withValues(alpha: 0.2) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isActive ? const Color(0xFF00E5FF) : Colors.white24,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: isActive ? const Color(0xFF00E5FF) : Colors.white70,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: isActive ? const Color(0xFF00E5FF) : Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
