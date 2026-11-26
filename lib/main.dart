import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:geolocator/geolocator.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Services
import 'services/driving_score_service.dart';
import 'services/driving_persona_service.dart';
import 'services/backup_service.dart';
import 'services/call_auto_responder_service.dart';
import 'services/fuel_expense_service.dart';
import 'services/driver_fatigue_detector_service.dart'; // Background ML Drowsiness Service
import 'services/hazard_detection_service.dart'; // Crowdsourced Hazard Safety Service
import 'services/voice_assistant_service.dart'; // Hands-Free Wake-Word & Google Assistant Service
import 'services/waypoint_service.dart';

// Widgets & Dialogs
import 'widgets/storage_picker_dialog.dart';
import 'widgets/live_route_map_widget.dart';

// Screens
import 'screens/driving_mode_screen.dart';
import 'screens/auth_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/voice_assistant_screen.dart';
import 'screens/live_route_map_screen.dart';
import 'screens/windshield_hud_screen.dart';
import 'package:latlong2/latlong.dart' hide Path;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(const DriveIQApp());
}

class DriveIQApp extends StatefulWidget {
  const DriveIQApp({super.key});

  @override
  State<DriveIQApp> createState() => _DriveIQAppState();
}

class _DriveIQAppState extends State<DriveIQApp> {
  bool _isDarkMode = true;

  void _toggleTheme(bool isDark) {
    setState(() {
      _isDarkMode = isDark;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DriveIQ',
      debugShowCheckedModeBanner: false,
      themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData.light().copyWith(
        scaffoldBackgroundColor: const Color(0xFFF5F7FA),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2979FF),
          brightness: Brightness.light,
        ),
      ),
      darkTheme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B101D),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2979FF),
          brightness: Brightness.dark,
        ),
      ),
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Center(
                child: CircularProgressIndicator(color: Color(0xFF00E5FF)),
              ),
            );
          }

          if (snapshot.hasData && snapshot.data != null) {
            final user = snapshot.data!;
            String displayName = user.displayName ?? '';
            if (displayName.isEmpty && user.email != null) {
              displayName = user.email!.split('@').first;
            }

            return MainNavigationScreen(
              userName: displayName.isNotEmpty ? displayName : 'Driver',
              isDarkMode: _isDarkMode,
              onThemeChanged: _toggleTheme,
              onLogout: () async {
                final GoogleSignIn googleSignIn = GoogleSignIn();
                if (await googleSignIn.isSignedIn()) {
                  await googleSignIn.signOut();
                }
                await FirebaseAuth.instance.signOut();
              },
            );
          }

          return AuthScreen(
            onLoginSuccess: (userName) {},
          );
        },
      ),
    );
  }
}

// ==========================================
// MAIN NAVIGATION CONTROLLER
// ==========================================
class MainNavigationScreen extends StatefulWidget {
  final String userName;
  final bool isDarkMode;
  final Function(bool) onThemeChanged;
  final VoidCallback onLogout;

  const MainNavigationScreen({
    super.key,
    required this.userName,
    required this.isDarkMode,
    required this.onThemeChanged,
    required this.onLogout,
  });

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _currentIndex = 0;
  late String _currentUserName;

  final List<TripLog> _savedTrips = [];
  final List<TripLog> _trashedTrips = [];

  @override
  void initState() {
    super.initState();
    _currentUserName = widget.userName;
    _loadStoredData();

    // Configure Voice Assistant Navigation and Wake-Word Triggers
    VoiceAssistantService.instance.delegateNavigateTab = (tab) {
      if (mounted) _changeTab(tab);
    };
    VoiceAssistantService.instance.onWakeWordTriggered = () {
      if (mounted && _currentIndex != 2) {
        _changeTab(2);
      }
    };
    // Initialize Voice Assistant service without auto-starting microphone
    VoiceAssistantService.instance.init();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      StoragePickerDialog.checkAndShow(context);
    });
  }

  Future<void> _loadStoredData() async {
    final prefs = await SharedPreferences.getInstance();

    final String? tripsJson = prefs.getString('saved_trips_data');
    if (tripsJson != null && tripsJson.isNotEmpty) {
      try {
        final List<dynamic> decoded = jsonDecode(tripsJson);
        setState(() {
          _savedTrips.clear();
          _savedTrips.addAll(decoded.map((item) => TripLog.fromJson(item)).toList());
        });
      } catch (e) {
        debugPrint('Error loading saved trips: $e');
      }
    }

    final String? trashJson = prefs.getString('trashed_trips_data');
    if (trashJson != null && trashJson.isNotEmpty) {
      try {
        final List<dynamic> decodedTrash = jsonDecode(trashJson);
        setState(() {
          _trashedTrips.clear();
          _trashedTrips.addAll(decodedTrash.map((item) => TripLog.fromJson(item)).toList());
        });
      } catch (e) {
        debugPrint('Error loading trashed trips: $e');
      }
    }
  }

  Future<void> _persistAllData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'saved_trips_data',
      jsonEncode(_savedTrips.map((t) => t.toJson()).toList()),
    );
    await prefs.setString(
      'trashed_trips_data',
      jsonEncode(_trashedTrips.map((t) => t.toJson()).toList()),
    );
  }

  void _addTripLog(TripLog newTrip) {
    setState(() {
      _savedTrips.insert(0, newTrip);
    });
    _persistAllData();

    BackupService.createBackup(
      trips: _savedTrips,
      trashTrips: _trashedTrips,
      context: context,
    );
  }

  void _moveToTrash(List<String> idsToTrash) {
    setState(() {
      final moved = _savedTrips.where((t) => idsToTrash.contains(t.id)).toList();
      _trashedTrips.insertAll(0, moved);
      _savedTrips.removeWhere((t) => idsToTrash.contains(t.id));
    });
    _persistAllData();

    BackupService.createBackup(
      trips: _savedTrips,
      trashTrips: _trashedTrips,
      context: context,
    );
  }

  void _restoreFromTrash(List<String> idsToRestore) {
    setState(() {
      final restored = _trashedTrips.where((t) => idsToRestore.contains(t.id)).toList();
      _savedTrips.insertAll(0, restored);
      _trashedTrips.removeWhere((t) => idsToRestore.contains(t.id));
    });
    _persistAllData();

    BackupService.createBackup(
      trips: _savedTrips,
      trashTrips: _trashedTrips,
      context: context,
    );
  }

  void _permanentDelete(List<String> idsToDelete) {
    setState(() {
      _trashedTrips.removeWhere((t) => idsToDelete.contains(t.id));
    });
    _persistAllData();

    BackupService.createBackup(
      trips: _savedTrips,
      trashTrips: _trashedTrips,
      context: context,
    );
  }

  void _changeTab(int index) {
    if (_currentIndex == 2 && index != 2) {
      // User switched away from Assistant tab: release microphone immediately
      VoiceAssistantService.instance.cancel();
    }
    setState(() {
      _currentIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> screens = [
      DriveIQHomeScreen(
        userName: _currentUserName,
        onTripEnded: _addTripLog,
        onNavigateToTab: _changeTab,
      ),
      DrivingModeScreen(
        tripLogs: _savedTrips,
        trashedTrips: _trashedTrips,
        onMoveToTrash: _moveToTrash,
        onRestoreFromTrash: _restoreFromTrash,
        onPermanentDelete: _permanentDelete,
        userName: _currentUserName,
      ),
      VoiceAssistantScreen(
        onNavigateToTab: _changeTab,
      ),
      ProfileScreen(
        userName: _currentUserName,
        isDarkMode: widget.isDarkMode,
        onThemeChanged: widget.onThemeChanged,
        onNameUpdated: (newName) {
          setState(() {
            _currentUserName = newName;
          });
        },
        onLogout: widget.onLogout,
        tripLogs: _savedTrips,
        onTripsRestored: (restoredTrips, restoredTrash) {
          setState(() {
            _savedTrips
              ..clear()
              ..addAll(restoredTrips);
            _trashedTrips
              ..clear()
              ..addAll(restoredTrash);
          });
          _persistAllData();
        },
      ),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFF060B18),
      body: IndexedStack(
        index: _currentIndex,
        children: screens,
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF060B18),
          border: Border(
            top: BorderSide(
              color: const Color(0xFF00E5FF).withValues(alpha: 0.15),
              width: 1,
            ),
          ),
        ),
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _buildNavItem(0, Icons.home_filled, 'Home', const Color(0xFF00E5FF)),
            _buildNavItem(1, Icons.directions_car_outlined, 'Driving Mode', const Color(0xFFE040FB)),
            _buildNavItem(2, Icons.mic_none_outlined, 'Assistant', const Color(0xFF82B1FF)),
            _buildNavItem(3, Icons.person_outline_rounded, 'Profile', const Color(0xFF90A4AE)),
          ],
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label, Color accentColor) {
    final bool isSelected = _currentIndex == index;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _changeTab(index),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 3,
            decoration: BoxDecoration(
              color: isSelected ? const Color(0xFF00E5FF) : Colors.transparent,
              borderRadius: BorderRadius.circular(2),
              boxShadow: isSelected
                  ? [
                      const BoxShadow(
                        color: Color(0xFF00E5FF),
                        blurRadius: 8,
                        spreadRadius: 1,
                      ),
                    ]
                  : null,
            ),
          ),
          const SizedBox(height: 6),
          Icon(
            icon,
            color: isSelected ? const Color(0xFF00E5FF) : accentColor,
            size: 24,
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: isSelected ? const Color(0xFF00E5FF) : const Color(0xFF8FA0B8),
              fontSize: 11,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

// ==========================================
// HOME DASHBOARD WITH CUSTOM SPEED LIMIT
// ==========================================
class DriveIQHomeScreen extends StatefulWidget {
  final String userName;
  final Function(TripLog) onTripEnded;
  final Function(int) onNavigateToTab;

  const DriveIQHomeScreen({
    super.key,
    required this.userName,
    required this.onTripEnded,
    required this.onNavigateToTab,
  });

  @override
  State<DriveIQHomeScreen> createState() => _DriveIQHomeScreenState();
}

class _DriveIQHomeScreenState extends State<DriveIQHomeScreen> {
  double _currentSpeedKmh = 0.0;
  double _totalDistanceMeters = 0.0;
  double _maxSpeedKmh = 0.0;
  int _secondsElapsed = 0;

  final DrivingScoreEngine _scoreEngine = DrivingScoreEngine();

  // Dynamic Speed Limit (User Adjustable)
  double _speedLimitKmh = 60.0; // Default set to 60 km/h
  final AudioPlayer _alarmPlayer = AudioPlayer();
  bool _isAlarmPlaying = false;

  Timer? _timer;
  StreamSubscription<Position>? _positionSubscription;

  Position? _lastPosition;
  bool _isTripActive = false;
  bool _isGpsOn = true;
  bool _isMapView = false;
  final List<LatLng> _routePoints = [];

  @override
  void initState() {
    super.initState();
    _initAudioAlarm();
    _startLocationTracking();

    // Connect voice assistant delegates for trip, HUD, map, and speed controls
    VoiceAssistantService.instance.delegateStartTrip = () {
      if (!_isTripActive) _toggleTrip();
    };
    VoiceAssistantService.instance.delegateStopTrip = () {
      if (_isTripActive) _toggleTrip();
    };
    VoiceAssistantService.instance.delegateOpenHud = () {
      _openWindshieldHud();
    };
    VoiceAssistantService.instance.delegateOpenRouteMap = () {
      _openFullscreenRouteMap();
    };
    VoiceAssistantService.instance.delegateGetCurrentSpeed = () => _currentSpeedKmh;
    VoiceAssistantService.instance.delegateGetCurrentPosition = () => _lastPosition;
    VoiceAssistantService.instance.delegateSetSpeedLimit = (val) {
      if (mounted) setState(() => _speedLimitKmh = val);
    };
    VoiceAssistantService.instance.delegateSetWaypointAndOpenMap = (waypoint) {
      if (mounted) {
        setState(() {
          _isMapView = true;
        });
        _openFullscreenRouteMap(targetWaypoint: waypoint);
      }
    };
  }

  void _initAudioAlarm() async {
    await _alarmPlayer.setReleaseMode(ReleaseMode.loop);
  }

  /// Check real-time speed against user's custom speed limit
  void _checkSpeedLimit(double speedKmh) async {
    if (speedKmh >= _speedLimitKmh) {
      if (!_isAlarmPlaying) {
        _isAlarmPlaying = true;
        try {
          await _alarmPlayer.play(AssetSource('sounds/overspeed_alarm.mp3'));
        } catch (_) {}
      }
    } else {
      if (_isAlarmPlaying) {
        _isAlarmPlaying = false;
        await _alarmPlayer.stop();
      }
    }
  }

  /// Dialog allowing user to manually adjust speed limit
  void _showSetSpeedLimitDialog() {
    double tempSpeedLimit = _speedLimitKmh;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          backgroundColor: const Color(0xFF101726),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.speed_rounded, color: Color(0xFF00E5FF)),
              SizedBox(width: 10),
              Text(
                'Set Custom Speed Limit',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Adjust the limit according to local city rules (e.g., 60 km/h for Chandigarh).',
                style: TextStyle(color: Colors.grey, fontSize: 13),
              ),
              const SizedBox(height: 20),
              Text(
                '${tempSpeedLimit.toInt()} km/h',
                style: const TextStyle(
                  fontSize: 42,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF00E5FF),
                ),
              ),
              const SizedBox(height: 10),
              Slider(
                value: tempSpeedLimit,
                min: 30.0,
                max: 150.0,
                divisions: 24, // 5 km/h steps
                activeColor: const Color(0xFF00E5FF),
                inactiveColor: Colors.white12,
                label: '${tempSpeedLimit.toInt()} km/h',
                onChanged: (value) {
                  setModalState(() {
                    tempSpeedLimit = value;
                  });
                },
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildCityPresetButton('City (50)', 50.0, (val) => setModalState(() => tempSpeedLimit = val)),
                  _buildCityPresetButton('Chandigarh (60)', 60.0, (val) => setModalState(() => tempSpeedLimit = val)),
                  _buildCityPresetButton('Highway (80)', 80.0, (val) => setModalState(() => tempSpeedLimit = val)),
                ],
              )
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E5FF)),
              onPressed: () {
                setState(() {
                  _speedLimitKmh = tempSpeedLimit;
                });
                Navigator.pop(context);
                _showSnackBar('Speed limit set to ${_speedLimitKmh.toInt()} km/h');
              },
              child: const Text('Save Limit', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCityPresetButton(String label, double speed, Function(double) onSelect) {
    return GestureDetector(
      onTap: () => onSelect(speed),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 11),
        ),
      ),
    );
  }

  Future<bool> _checkAndRequestPermission() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _showSnackBar('Location services are disabled.');
      return false;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        _showSnackBar('Location permission denied.');
        return false;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      _showSnackBar('Location permissions are permanently denied.');
      return false;
    }

    return true;
  }

  Future<void> _startLocationTracking() async {
    if (!_isGpsOn) return;
    bool hasPermission = await _checkAndRequestPermission();
    if (!hasPermission) return;

    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
        ),
      );
      if (mounted) {
        setState(() {
          _lastPosition = pos;
        });
      }
    } catch (_) {}

    await _positionSubscription?.cancel();
    const LocationSettings locationSettings = LocationSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 2,
    );

    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen((Position position) {
      if (!_isGpsOn) return;

      double rawSpeedKmh = position.speed < 0 ? 0.0 : (position.speed * 3.6);
      // Suppress stationary GPS drift/noise under 2.5 km/h threshold
      double filteredSpeedKmh = rawSpeedKmh < 2.5 ? 0.0 : rawSpeedKmh;

      if (_isTripActive) {
        if (_lastPosition != null) {
          double deltaMeters = Geolocator.distanceBetween(
            _lastPosition!.latitude,
            _lastPosition!.longitude,
            position.latitude,
            position.longitude,
          );

          // Only accumulate distance & route coordinates if vehicle is genuinely moving
          // (prevents stationary GPS drift from accumulating fake distance or jittering path)
          if (filteredSpeedKmh >= 2.5 && deltaMeters >= 3.0) {
            _totalDistanceMeters += deltaMeters;
            _routePoints.add(LatLng(position.latitude, position.longitude));
          }
        } else if (filteredSpeedKmh >= 2.5) {
          _routePoints.add(LatLng(position.latitude, position.longitude));
        }

        _scoreEngine.registerSpeedTick(filteredSpeedKmh, _speedLimitKmh);
        _checkSpeedLimit(filteredSpeedKmh);

        if (filteredSpeedKmh > _maxSpeedKmh) {
          _maxSpeedKmh = filteredSpeedKmh;
        }
      }

      _lastPosition = position;

      if (mounted) {
        setState(() {
          // If trip is stopped, vehicle is not in a trip; speedometer remains 0 km/h
          _currentSpeedKmh = _isTripActive ? filteredSpeedKmh : 0.0;
        });
      }
    });
  }

  void _toggleTrip() async {
    if (_isTripActive) {
      _timer?.cancel();
      _scoreEngine.stopTrip();

      // Stop Call Responder, Driver Drowsiness Detector, and Hazard Safety Service
      CallAutoResponderService.stopListening();
      await DriverFatigueDetectorService.stopMonitoring();
      await HazardDetectionService.stopService();

      if (_isAlarmPlaying) {
        _isAlarmPlaying = false;
        await _alarmPlayer.stop();
      }

      if (_secondsElapsed > 0) {
        double distanceKm = _totalDistanceMeters / 1000;
        double avgSpeed = _secondsElapsed > 0 ? (distanceKm / (_secondsElapsed / 3600)) : 0.0;

        // Calculate automatic fuel expense
        final costData = await FuelExpenseService.calculateTripCost(distanceKm);
        double tripCost = costData['totalCost'];
        double fuelUsed = costData['litersConsumed'];
        String currency = costData['currencySymbol'];

        final now = DateTime.now();
        final months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
        final formattedDate = '${months[now.month - 1]} ${now.day}, ${now.year}';

        final metrics = _scoreEngine.calculateTripScore(distanceKm: distanceKm);
        final savings = DrivingPersonaService.calculateSavingsForTrip(
          distanceKm: distanceKm,
          overallScore: metrics.overallScore,
        );

        final newTrip = TripLog(
          id: now.millisecondsSinceEpoch.toString(),
          date: formattedDate,
          duration: _formatTime(_secondsElapsed),
          distance: '${distanceKm.toStringAsFixed(1)} km',
          avgSpeed: '${avgSpeed.toStringAsFixed(0)} km/h',
          overallScore: metrics.overallScore,
          accelerationScore: metrics.accelerationScore,
          brakingScore: metrics.brakingScore,
          corneringScore: metrics.corneringScore,
          speedScore: metrics.speedScore,
          harshBrakingCount: metrics.harshBrakingCount,
          hardAccelerationCount: metrics.hardAccelerationCount,
          sharpTurnCount: metrics.sharpTurnCount,
          overspeedSeconds: metrics.overspeedSeconds,
          safetyLevel: metrics.safetyLevel,
          fuelSavedLiters: savings['fuelSavedLiters'],
          co2SavedKg: savings['co2SavedKg'],
        );

        widget.onTripEnded(newTrip);

        _showTripSummaryDialog(
          metrics,
          distanceKm,
          fuelUsed,
          tripCost,
          currency,
          savings['co2SavedKg'] ?? 0.0,
        );
      }

      setState(() {
        _isTripActive = false;
        _secondsElapsed = 0;
        _currentSpeedKmh = 0.0;
        _totalDistanceMeters = 0.0;
        _maxSpeedKmh = 0.0;
      });
    } else {
      if (!_isGpsOn) {
        _showSnackBar('Please enable GPS toggle first.');
        return;
      }

      bool hasPermission = await _checkAndRequestPermission();
      if (!hasPermission) return;

      // Start Call Responder, Driver Drowsiness Service, and Hazard Detection Radar
      CallAutoResponderService.startListening(isDrivingMode: true);
      await DriverFatigueDetectorService.startMonitoring();
      await HazardDetectionService.startService();

      setState(() {
        _isTripActive = true;
        _secondsElapsed = 0;
        _currentSpeedKmh = 0.0;
        _totalDistanceMeters = 0.0;
        _maxSpeedKmh = 0.0;
        _routePoints.clear();
        if (_lastPosition != null) {
          _routePoints.add(LatLng(_lastPosition!.latitude, _lastPosition!.longitude));
        }
      });

      _scoreEngine.startTrip();

      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (mounted) {
          setState(() {
            _secondsElapsed++;
          });
        }
      });

      if (_positionSubscription == null) {
        _startLocationTracking();
      }
    }
  }

  void _showTripSummaryDialog(
    DrivingMetrics metrics,
    double distanceKm,
    double fuelUsed,
    double tripCost,
    String currency,
    double co2SavedKg,
  ) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF101726),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Trip Summary & Safety Score',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${metrics.overallScore}/100',
                style: TextStyle(
                  fontSize: 42,
                  fontWeight: FontWeight.bold,
                  color: metrics.overallScore >= 80 ? const Color(0xFF00E5FF) : Colors.orangeAccent,
                ),
              ),
              Text(
                metrics.safetyLevel,
                style: const TextStyle(color: Colors.grey, fontSize: 14),
              ),
              const Divider(height: 25, color: Colors.white12),
              
              // Fuel Cost & Carbon Section
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF00E5FF).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.2)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Estimated Fuel Cost', style: TextStyle(color: Colors.grey, fontSize: 11)),
                        SizedBox(height: 2),
                        Text('Expense Overview', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      ],
                    ),
                    Text(
                      '$currency${tripCost.toStringAsFixed(2)}',
                      style: const TextStyle(
                        color: Color(0xFF00E5FF),
                        fontWeight: FontWeight.bold,
                        fontSize: 20,
                      ),
                    ),
                  ],
                ),
              ),
              if (co2SavedKg > 0.0) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF00E676).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF00E676).withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.eco_rounded, color: Color(0xFF00E676), size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Eco Driving prevented ${co2SavedKg.toStringAsFixed(2)} kg CO₂ emissions!',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF00E676),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 15),

              _buildScoreRow('Fuel Consumed', '${fuelUsed.toStringAsFixed(2)} Liters'),
              _buildScoreRow('Smooth Braking', '${metrics.brakingScore}% (${metrics.harshBrakingCount} harsh)'),
              _buildScoreRow('Acceleration', '${metrics.accelerationScore}% (${metrics.hardAccelerationCount} hard)'),
              _buildScoreRow('Cornering', '${metrics.corneringScore}% (${metrics.sharpTurnCount} sharp turns)'),
              _buildScoreRow('Speed Compliance', '${metrics.speedScore}%'),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E5FF)),
            onPressed: () => Navigator.pop(context),
            child: const Text('Done', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildScoreRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.grey, fontSize: 13)),
          Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
        ],
      ),
    );
  }

  void _toggleGpsPermission() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(
              _isGpsOn ? Icons.location_on : Icons.location_off,
              color: const Color(0xFF00E5FF),
            ),
            const SizedBox(width: 10),
            Text(_isGpsOn ? 'Disable GPS?' : 'Allow GPS Location?'),
          ],
        ),
        content: Text(
          _isGpsOn
              ? 'Turning off GPS will pause live location tracking.'
              : 'DriveIQ requires GPS permission for real-time speed and trip tracking.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2979FF)),
            onPressed: () {
              setState(() {
                _isGpsOn = !_isGpsOn;
                if (!_isGpsOn) {
                  if (_isTripActive) {
                    _toggleTrip();
                  }
                  _positionSubscription?.cancel();
                  _positionSubscription = null;
                } else {
                  _startLocationTracking();
                }
              });
              Navigator.pop(context);
            },
            child: Text(_isGpsOn ? 'Turn Off' : 'Allow Permission'),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleRouteMapView() async {
    if (!_isGpsOn) {
      _showSnackBar('Please enable GPS toggle at top right to view live route map.');
      return;
    }

    final hasPerm = await _checkAndRequestPermission();
    if (!hasPerm) return;

    if (_positionSubscription == null) {
      _startLocationTracking();
    }

    setState(() {
      _isMapView = !_isMapView;
    });
  }

  void _openFullscreenRouteMap({MapWaypoint? targetWaypoint}) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => LiveRouteMapScreen(
          currentPosition: _lastPosition,
          routePoints: _routePoints,
          isTripActive: _isTripActive,
          currentSpeedKmh: _currentSpeedKmh,
          speedLimitKmh: _speedLimitKmh,
          totalDistanceMeters: _totalDistanceMeters,
          secondsElapsed: _secondsElapsed,
          onToggleTrip: _toggleTrip,
          targetWaypoint: targetWaypoint ?? WaypointService.activeWaypoint,
        ),
      ),
    );
  }

  void _openWindshieldHud() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => WindshieldHudScreen(
          initialSpeedKmh: _currentSpeedKmh,
          speedLimitKmh: _speedLimitKmh,
          isTripActive: _isTripActive,
          totalDistanceMeters: _totalDistanceMeters,
          secondsElapsed: _secondsElapsed,
          initialPosition: _lastPosition,
          onToggleTrip: _toggleTrip,
        ),
      ),
    );
  }

  Widget _buildViewSelector() {
    return Container(
      margin: const EdgeInsets.only(top: 10, bottom: 6),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF0A1526).withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFF00E5FF).withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () {
                if (_isMapView) setState(() => _isMapView = false);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: !_isMapView ? const Color(0xFF00E5FF).withValues(alpha: 0.2) : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                  border: !_isMapView
                      ? Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.7))
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.speed_rounded,
                      color: !_isMapView ? const Color(0xFF00E5FF) : const Color(0xFF8FA0B8),
                      size: 15,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Speedometer',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: !_isMapView ? Colors.white : const Color(0xFF8FA0B8),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: _toggleRouteMapView,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: _isMapView ? const Color(0xFF00E5FF).withValues(alpha: 0.2) : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                  border: _isMapView
                      ? Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.7))
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.map_rounded,
                      color: _isMapView ? const Color(0xFF00E5FF) : const Color(0xFF8FA0B8),
                      size: 15,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Live Map',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: _isMapView ? Colors.white : const Color(0xFF8FA0B8),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: _openWindshieldHud,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.flip_to_front_rounded,
                      color: Color(0xFF00E5FF),
                      size: 15,
                    ),
                    SizedBox(width: 4),
                    Text(
                      'HUD Mode',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF00E5FF),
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

  String _formatTime(int totalSeconds) {
    int minutes = totalSeconds ~/ 60;
    int seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  void _showSnackBar(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: const Color(0xFF00E5FF)),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _positionSubscription?.cancel();
    _alarmPlayer.dispose();
    _scoreEngine.stopTrip();
    CallAutoResponderService.stopListening();
    DriverFatigueDetectorService.stopMonitoring();
    HazardDetectionService.stopService();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    double avgSpeed = _secondsElapsed > 0
        ? ((_totalDistanceMeters / 1000) / (_secondsElapsed / 3600))
        : 0.0;

    final displayName = widget.userName.isNotEmpty ? widget.userName : 'Kunal Rajput';

    return Scaffold(
      backgroundColor: const Color(0xFF060B18),
      body: Stack(
        children: [
          // 1. Futuristic Cyber Street Grid Map Background
          Positioned.fill(
            child: CustomPaint(
              painter: CyberMapGridPainter(),
            ),
          ),

          // 2. Main Content
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 8.0),
              child: Column(
                children: [
                  // --- TOP HEADER ---
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Hi, $displayName 👋',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: 0.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: _isTripActive
                                        ? const Color(0xFF00E676)
                                        : const Color(0xFFFF5252),
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: (_isTripActive
                                                ? const Color(0xFF00E676)
                                                : const Color(0xFFFF5252))
                                            .withValues(alpha: 0.7),
                                        blurRadius: 8,
                                        spreadRadius: 1,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _isTripActive ? 'Trip Active' : 'Trip Stopped',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: Color(0xFF8FA0B8),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // HUD Windshield Mode Button
                          GestureDetector(
                            onTap: _openWindshieldHud,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0A1526).withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: const Color(0xFF00E5FF),
                                  width: 1.2,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF00E5FF).withValues(alpha: 0.25),
                                    blurRadius: 8,
                                  ),
                                ],
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.flip_to_front_rounded,
                                    color: Color(0xFF00E5FF),
                                    size: 13,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'HUD',
                                    style: TextStyle(
                                      color: Color(0xFF00E5FF),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // GPS ON/OFF Pill Button
                          GestureDetector(
                            onTap: _toggleGpsPermission,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0A1526).withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: _isGpsOn ? const Color(0xFF0077FE) : Colors.redAccent,
                                  width: 1.2,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: (_isGpsOn ? const Color(0xFF0077FE) : Colors.redAccent)
                                        .withValues(alpha: 0.35),
                                    blurRadius: 10,
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.navigation,
                                    color: _isGpsOn ? const Color(0xFF00B0FF) : Colors.redAccent,
                                    size: 12,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    _isGpsOn ? 'GPS ON' : 'GPS OFF',
                                    style: TextStyle(
                                      color: _isGpsOn ? const Color(0xFF00B0FF) : Colors.redAccent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),

              const SizedBox(height: 14),

                  // --- SPEED LIMIT CARD ---
                  GestureDetector(
                    onTap: _showSetSpeedLimitDialog,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF0D1E36), Color(0xFF0A1628)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF00E5FF).withValues(alpha: 0.18),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  const Color(0xFF00E5FF).withValues(alpha: 0.25),
                                  const Color(0xFF0077FE).withValues(alpha: 0.15),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFF00E5FF).withValues(alpha: 0.5),
                              ),
                            ),
                            child: const Icon(
                              Icons.speed_rounded,
                              color: Color(0xFF00E5FF),
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'City Speed Limit',
                                style: TextStyle(
                                  color: Color(0xFF8FA0B8),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${_speedLimitKmh.toInt()} km/h',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 19,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF00E5FF).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: const Color(0xFF00E5FF).withValues(alpha: 0.6),
                                width: 1.2,
                              ),
                            ),
                            child: const Text(
                              'Change >',
                              style: TextStyle(
                                color: Color(0xFF00E5FF),
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  _buildViewSelector(),

                  if (_isMapView)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4.0, bottom: 8.0),
                        child: LiveRouteMapWidget(
                          currentPosition: _lastPosition,
                          routePoints: _routePoints,
                          isTripActive: _isTripActive,
                          currentSpeedKmh: _currentSpeedKmh,
                          speedLimitKmh: _speedLimitKmh,
                          totalDistanceMeters: _totalDistanceMeters,
                          secondsElapsed: _secondsElapsed,
                          onToggleFullscreen: _openFullscreenRouteMap,
                        ),
                      ),
                    )
                  else ...[
                    const Spacer(flex: 2),

                    // --- SPEEDOMETER & TRIP TIME CARD ROW ---
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Dual-arc futuristic glowing speedometer
                      Expanded(
                        flex: 6,
                        child: Center(
                          child: SizedBox(
                            width: 195,
                            height: 195,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                CustomPaint(
                                  size: const Size(195, 195),
                                  painter: FuturisticSpeedometerPainter(
                                    speedPercent: _speedLimitKmh > 0
                                        ? (_currentSpeedKmh / _speedLimitKmh)
                                        : 0.0,
                                    isOverspeed: _currentSpeedKmh >= _speedLimitKmh,
                                  ),
                                ),
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      _currentSpeedKmh.toStringAsFixed(0),
                                      style: TextStyle(
                                        fontSize: 50,
                                        fontWeight: FontWeight.w800,
                                        height: 1.0,
                                        color: _currentSpeedKmh >= _speedLimitKmh
                                            ? const Color(0xFFFF2A55)
                                            : Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _currentSpeedKmh >= _speedLimitKmh ? 'OVERSPEED' : 'km/h',
                                      style: TextStyle(
                                        color: _currentSpeedKmh >= _speedLimitKmh
                                            ? const Color(0xFFFF2A55)
                                            : const Color(0xFF00E5FF),
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(width: 14),

                      // Floating frosted glass Trip Time Card
                      Expanded(
                        flex: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF0F223D), Color(0xFF0A1728)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: const Color(0xFF00E5FF).withValues(alpha: 0.35),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF00E5FF).withValues(alpha: 0.15),
                                blurRadius: 14,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFF00E5FF).withValues(alpha: 0.15),
                                  border: Border.all(
                                    color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.access_time_rounded,
                                  color: Color(0xFF00E5FF),
                                  size: 20,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                _formatTime(_secondsElapsed),
                                style: const TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Trip Time',
                                style: TextStyle(
                                  color: Color(0xFF8FA0B8),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),

                  const Spacer(flex: 3),

                  // --- 3 STAT CARDS ROW WITH PROTRUDING BADGES ---
                  Row(
                    children: [
                      // Distance Card
                      Expanded(
                        child: _buildStatCard(
                          badgeIcon: Icons.location_on_rounded,
                          badgeColor: const Color(0xFF00E676),
                          smallIcon: Icons.location_on,
                          label: 'Distance',
                          value: (_totalDistanceMeters / 1000).toStringAsFixed(1),
                          unit: 'km',
                        ),
                      ),
                      const SizedBox(width: 10),

                      // Avg Speed Card
                      Expanded(
                        child: _buildStatCard(
                          badgeIcon: Icons.bolt_rounded,
                          badgeColor: const Color(0xFF00E5FF),
                          smallIcon: Icons.bolt,
                          label: 'Avg Speed',
                          value: avgSpeed.isNaN ? '0' : avgSpeed.toStringAsFixed(0),
                          unit: 'km/h',
                        ),
                      ),
                      const SizedBox(width: 10),

                      // Max Speed Card
                      Expanded(
                        child: _buildStatCard(
                          badgeIcon: Icons.trending_up_rounded,
                          badgeColor: const Color(0xFFE040FB),
                          smallIcon: Icons.trending_up,
                          label: 'Max Speed',
                          value: _maxSpeedKmh.toStringAsFixed(0),
                          unit: 'km/h',
                        ),
                      ),
                    ],
                  ),

                  const Spacer(flex: 2),
                  ],

                  // --- BOTTOM ACTION BUTTONS BAR ---
                  Row(
                    children: [
                      // Start Trip / Stop Trip Button
                      Expanded(
                        child: GestureDetector(
                          onTap: _toggleTrip,
                          child: Container(
                            height: 52,
                            decoration: BoxDecoration(
                              gradient: _isTripActive
                                  ? const LinearGradient(
                                      colors: [Color(0xFFFF2A55), Color(0xFFFF5252)],
                                    )
                                  : const LinearGradient(
                                      colors: [Color(0xFF00F5FF), Color(0xFF00A3FF)],
                                    ),
                              borderRadius: BorderRadius.circular(26),
                              boxShadow: [
                                BoxShadow(
                                  color: (_isTripActive
                                          ? const Color(0xFFFF2A55)
                                          : const Color(0xFF00E5FF))
                                      .withValues(alpha: 0.5),
                                  blurRadius: 18,
                                  spreadRadius: 1,
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  _isTripActive ? Icons.stop_rounded : Icons.play_arrow_rounded,
                                  color: Colors.black,
                                  size: 24,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  _isTripActive ? 'Stop Trip' : 'Start Trip',
                                  style: const TextStyle(
                                    color: Colors.black,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Center Speak Orb Button
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10.0),
                        child: GestureDetector(
                          onTap: () {
                            widget.onNavigateToTab(2);
                            VoiceAssistantService.instance.triggerAssistantFlow();
                          },
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 58,
                                height: 58,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const RadialGradient(
                                    colors: [
                                      Color(0xFF00E5FF),
                                      Color(0xFF2979FF),
                                      Color(0xFF7B2CBF),
                                    ],
                                  ),
                                  border: Border.all(
                                    color: const Color(0xFF00E5FF).withValues(alpha: 0.6),
                                    width: 2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
                                      blurRadius: 14,
                                      spreadRadius: 1,
                                    ),
                                    BoxShadow(
                                      color: const Color(0xFF7B2CBF).withValues(alpha: 0.35),
                                      blurRadius: 20,
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.mic_rounded,
                                  color: Colors.white,
                                  size: 28,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Speak',
                                style: TextStyle(
                                  color: Color(0xFF8FA0B8),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Route / Dashboard Button
                      Expanded(
                        child: GestureDetector(
                          onTap: _toggleRouteMapView,
                          child: Container(
                            height: 52,
                            decoration: BoxDecoration(
                              gradient: _isMapView
                                  ? const LinearGradient(
                                      colors: [Color(0xFF00E5FF), Color(0xFF00A3FF)],
                                    )
                                  : null,
                              color: _isMapView ? null : const Color(0xFF0A1628).withValues(alpha: 0.9),
                              borderRadius: BorderRadius.circular(26),
                              border: Border.all(
                                color: const Color(0xFF00E5FF),
                                width: 1.8,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF00E5FF)
                                      .withValues(alpha: _isMapView ? 0.6 : 0.35),
                                  blurRadius: 15,
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  _isMapView ? Icons.speed_rounded : Icons.map_outlined,
                                  color: _isMapView ? Colors.black : const Color(0xFF00E5FF),
                                  size: 22,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _isMapView ? 'Dashboard' : 'Route',
                                  style: TextStyle(
                                    color: _isMapView ? Colors.black : Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard({
    required IconData badgeIcon,
    required Color badgeColor,
    required IconData smallIcon,
    required String label,
    required String value,
    required String unit,
  }) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.only(top: 24, bottom: 14, left: 10, right: 6),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0E1F36), Color(0xFF091426)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: badgeColor.withValues(alpha: 0.35),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: badgeColor.withValues(alpha: 0.12),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(smallIcon, color: badgeColor, size: 14),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      label,
                      style: const TextStyle(
                        color: Color(0xFF8FA0B8),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    value,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    unit,
                    style: const TextStyle(
                      color: Color(0xFF00E5FF),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Floating Protruding Top Badge
        Positioned(
          top: -15,
          child: Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  badgeColor.withValues(alpha: 0.35),
                  badgeColor.withValues(alpha: 0.15),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: badgeColor.withValues(alpha: 0.7),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: badgeColor.withValues(alpha: 0.4),
                  blurRadius: 10,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Icon(badgeIcon, color: badgeColor, size: 18),
          ),
        ),
      ],
    );
  }
}

class CyberMapGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // 1. Draw subtle cyber city map road lines in dark cyan
    final roadPaint = Paint()
      ..color = const Color(0xFF0E2542).withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    final thinRoadPaint = Paint()
      ..color = const Color(0xFF0E2542).withValues(alpha: 0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    // Stylized road network
    final path = Path();
    path.moveTo(0, size.height * 0.25);
    path.lineTo(size.width * 0.45, size.height * 0.22);
    path.lineTo(size.width * 0.55, size.height * 0.35);
    path.lineTo(size.width, size.height * 0.38);

    path.moveTo(size.width * 0.2, 0);
    path.lineTo(size.width * 0.25, size.height * 0.3);
    path.lineTo(size.width * 0.15, size.height * 0.5);
    path.lineTo(size.width * 0.3, size.height * 0.7);

    path.moveTo(size.width * 0.6, 0);
    path.lineTo(size.width * 0.55, size.height * 0.25);
    path.lineTo(size.width * 0.75, size.height * 0.45);
    path.lineTo(size.width * 0.7, size.height * 0.75);

    path.moveTo(0, size.height * 0.6);
    path.lineTo(size.width * 0.4, size.height * 0.58);
    path.lineTo(size.width * 0.6, size.height * 0.68);
    path.lineTo(size.width, size.height * 0.65);

    path.moveTo(size.width * 0.35, size.height * 0.15);
    path.lineTo(size.width * 0.85, size.height * 0.18);

    path.moveTo(size.width * 0.45, size.height * 0.35);
    path.lineTo(size.width * 0.4, size.height * 0.6);

    path.moveTo(size.width * 0.75, size.height * 0.45);
    path.lineTo(size.width * 0.95, size.height * 0.48);

    canvas.drawPath(path, roadPaint);

    final alleyPath = Path();
    alleyPath.moveTo(size.width * 0.05, size.height * 0.1);
    alleyPath.lineTo(size.width * 0.3, size.height * 0.2);
    alleyPath.moveTo(size.width * 0.1, size.height * 0.38);
    alleyPath.lineTo(size.width * 0.25, size.height * 0.42);
    alleyPath.moveTo(size.width * 0.65, size.height * 0.2);
    alleyPath.lineTo(size.width * 0.8, size.height * 0.3);
    alleyPath.moveTo(size.width * 0.55, size.height * 0.5);
    alleyPath.lineTo(size.width * 0.7, size.height * 0.6);
    canvas.drawPath(alleyPath, thinRoadPaint);

    // 2. Cyan Glowing Active Navigation Route Line
    final routeGlowPaint = Paint()
      ..color = const Color(0xFF00E5FF).withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);

    final routeLinePaint = Paint()
      ..color = const Color(0xFF00E5FF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    final routePath = Path();
    final start = Offset(size.width * 0.35, size.height * 0.42);
    final mid = Offset(size.width * 0.7, size.height * 0.52);
    final end = Offset(size.width * 0.64, size.height * 0.57);

    routePath.moveTo(start.dx, start.dy);
    routePath.quadraticBezierTo(size.width * 0.55, size.height * 0.45, mid.dx, mid.dy);
    routePath.lineTo(end.dx, end.dy);

    canvas.drawPath(routePath, routeGlowPaint);
    canvas.drawPath(routePath, routeLinePaint);

    // 3. Navigation Arrow Cursor (▲)
    final arrowPaint = Paint()
      ..color = const Color(0xFF00E5FF)
      ..style = PaintingStyle.fill;

    final arrowGlow = Paint()
      ..color = const Color(0xFF00E5FF).withValues(alpha: 0.6)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);

    final arrowPath = Path();
    final ax = end.dx;
    final ay = end.dy;
    arrowPath.moveTo(ax, ay - 8);
    arrowPath.lineTo(ax - 6, ay + 6);
    arrowPath.lineTo(ax, ay + 2);
    arrowPath.lineTo(ax + 6, ay + 6);
    arrowPath.close();

    canvas.drawPath(arrowPath, arrowGlow);
    canvas.drawPath(arrowPath, arrowPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class FuturisticSpeedometerPainter extends CustomPainter {
  final double speedPercent;
  final bool isOverspeed;

  FuturisticSpeedometerPainter({
    required this.speedPercent,
    required this.isOverspeed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 12;

    const startAngle = math.pi * 0.75; // 135 deg
    const sweepTotal = math.pi * 1.5;  // 270 deg

    // 1. Tick marks around the perimeter
    const tickCount = 36;
    for (int i = 0; i <= tickCount; i++) {
      final tickAngle = startAngle + (sweepTotal * (i / tickCount));
      final isMajor = i % 6 == 0;
      final outerR = radius + 6;
      final innerR = outerR - (isMajor ? 8 : 4);

      final p1 = Offset(center.dx + outerR * math.cos(tickAngle), center.dy + outerR * math.sin(tickAngle));
      final p2 = Offset(center.dx + innerR * math.cos(tickAngle), center.dy + innerR * math.sin(tickAngle));

      final tickPaint = Paint()
        ..color = isMajor
            ? const Color(0xFF00E5FF).withValues(alpha: 0.6)
            : const Color(0xFF8FA0B8).withValues(alpha: 0.25)
        ..strokeWidth = isMajor ? 1.5 : 1.0;

      canvas.drawLine(p1, p2, tickPaint);
    }

    // 2. Background Track Arc
    final bgPaint = Paint()
      ..color = const Color(0xFF0B1D33).withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      sweepTotal,
      false,
      bgPaint,
    );

    // 3. Active Neon Glow & Foreground Arc
    final clampedPercent = speedPercent.clamp(0.0, 1.0);
    final activeSweep = sweepTotal * clampedPercent;

    if (activeSweep > 0.01) {
      final glowColor = isOverspeed ? const Color(0xFFFF2A55) : const Color(0xFF00E5FF);
      final arcShader = LinearGradient(
        colors: isOverspeed
            ? [const Color(0xFFFF5252), const Color(0xFFFF2A55)]
            : [const Color(0xFF0077FE), const Color(0xFF00E5FF)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

      // Glow pass
      final glowPaint = Paint()
        ..color = glowColor.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 20
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        activeSweep,
        false,
        glowPaint,
      );

      // Sharp arc pass
      final activePaint = Paint()
        ..shader = arcShader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 12
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        activeSweep,
        false,
        activePaint,
      );

      // Glowing tip flare indicator
      final tipAngle = startAngle + activeSweep;
      final tipCenter = Offset(
        center.dx + radius * math.cos(tipAngle),
        center.dy + radius * math.sin(tipAngle),
      );

      // Outer flare
      canvas.drawCircle(
        tipCenter,
        8,
        Paint()
          ..color = (isOverspeed ? const Color(0xFFFF2A55) : const Color(0xFF00E5FF)).withValues(alpha: 0.8)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      // Bright inner core
      canvas.drawCircle(
        tipCenter,
        4,
        Paint()..color = Colors.white,
      );
    }

    // 4. Inner Dial Ring
    final innerRadius = radius - 20;
    final innerPaint = Paint()
      ..color = const Color(0xFF060D1A).withValues(alpha: 0.95)
      ..style = PaintingStyle.fill;

    canvas.drawCircle(center, innerRadius, innerPaint);

    final innerBorderPaint = Paint()
      ..color = const Color(0xFF00E5FF).withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    canvas.drawCircle(center, innerRadius, innerBorderPaint);
  }

  @override
  bool shouldRepaint(covariant FuturisticSpeedometerPainter oldDelegate) {
    return oldDelegate.speedPercent != speedPercent || oldDelegate.isOverspeed != isOverspeed;
  }
}