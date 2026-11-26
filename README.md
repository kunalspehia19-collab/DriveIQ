# DriveIQ — AI Driving Co-Pilot & Telemetry App

DriveIQ (`dhapp`) is a Flutter-based Android driving assistant and vehicle safety application built with real-time GPS telemetry, driver fatigue detection, crowdsourced hazard alerts, hands-free voice control, automatic call handling, and encrypted trip backup/PDF export.

---

## Key Features

### 1. Live Speedometer, Trip Tracking & Overspeed Alarm
- Real-time GPS speed, distance, trip duration, average speed, and max speed tracking with stationary drift filtering (`< 2.5 km/h`).
- Configurable **City Speed Limit** (`30–150 km/h`, with city/highway presets) that triggers an overspeed visual warning and looping audio alarm.
- Automatic trip cost, fuel consumption, and CO₂ emission savings calculation when a trip ends.

### 2. AI Safety Engines
- **Driving Score Engine (`lib/services/driving_score_service.dart`)**: Uses accelerometer sensor streams (`sensors_plus`) to detect hard acceleration, harsh braking, sharp cornering, and overspeeding, calculating a 0–100 trip safety score (`Excellent`, `Good`, `Risky`).
- **Driver Fatigue Detector (`lib/services/driver_fatigue_detector_service.dart`)**: Monitors the driver via the front camera using Google ML Kit Face Detection (`google_mlkit_face_detection`) and triggers an audio alert if both eyes remain closed across consecutive frames.
- **Road Hazard Radar (`lib/services/hazard_detection_service.dart`)**: Detects severe road bumps/potholes via Z-axis acceleration spikes, logs coordinates to Firebase Firestore (`road_hazards`), and speaks proximity warnings within 200 m.

### 3. Live Route Map & Windshield HUD
- **Live Route Map (`lib/widgets/live_route_map_widget.dart`, `lib/screens/live_route_map_screen.dart`)**: Interactive OpenStreetMap (`flutter_map`) with Dark Cyber and Standard OSM map themes, driven route polyline, heading indicator, and in-app waypoint guidance.
- **Windshield HUD (`lib/screens/windshield_hud_screen.dart`)**: Fullscreen OLED reflection mode with horizontal/vertical mirroring for dashboard windshield projection.

### 4. DriveIQ Voice Assistant & Hands-Free Actions
- Supports wake-word detection (`"Hi DriveIQ"`), tap-to-speak orb, and quick capability chips (`lib/screens/voice_assistant_screen.dart`, `lib/services/voice_assistant_service.dart`):
  - **Navigate Home & Set Home**: Saves your confirmed Home GPS location or searches an address via OpenStreetMap Nominatim (`lib/services/waypoint_service.dart`).
  - **Nearest Petrol Pump**: Queries real nearby fuel stations via OpenStreetMap Overpass API / Nominatim and sets an in-app route waypoint.
  - **Phone Call & Send SMS**: Contact lookup via `flutter_contacts` and automatic SMS sending via `another_telephony` (with system SMS fallback).
  - **Vehicle & Utility Controls**: Start Trip, Windshield HUD, Route Map, My Speed, live local Weather (Open-Meteo), Time/Date, Jokes, App Launching, and Media Playback controls (`lib/services/media_control_service.dart`).

### 5. Active-Trip Call Auto-Responder
- Automatically monitors incoming calls during an active trip (`lib/services/call_auto_responder_service.dart`, `android/app/src/main/kotlin/com/example/dhapp/MainActivity.kt`):
  - **1st Call**: Automatically sends `"I am currently driving. Please call later or reply with 'URGENT' if it is urgent."` and cuts/rejects the incoming call.
  - **Repeat Call (`< 5 minutes`)**: Automatically picks up the call and routes audio directly to connected Bluetooth devices (headset/car audio) or turns on the phone speakerphone when Bluetooth is not connected.

### 6. Driving Logs, Visible Storage & Password-Encrypted PDF Export
- **Driving Mode (`lib/screens/driving_mode_screen.dart`)**: View recorded trip logs, move logs to Trash/restore/permanently delete, and export reports to CSV or PDF (`lib/services/trip_export_service.dart`).
- **Backup Storage Location (`lib/widgets/storage_picker_dialog.dart`, `lib/services/storage_location_service.dart`)**: Store backups and exported PDFs visibly in Phone File Manager under **Internal Storage (`Download/DriveIQ`)** or a chosen **SD Card / custom folder** via Android MediaStore and Storage Access Framework (SAF).
- **Restore Encrypted Backup & Password-Protected PDF (`lib/screens/profile_screen.dart`, `lib/services/pdf_encryption_service.dart`, `lib/services/backup_service.dart`)**:
  - Export and download Driving Mode logs as a 128-bit RC4 standard password-encrypted PDF locked with the user's account email password.
  - Verifies the user's email password against Firebase Auth and the PDF's cryptographic headers before opening the unlocked PDF viewer, plus supports restoring `.diq` AES-encrypted backups.
  - Displays AI Driving Persona (`Eco Cruiser`, `City Commuter`, `Aggressive Accelerator`, etc.), Eco Safety Score, XP rank, and safety badges (`lib/services/driving_persona_service.dart`).

---

## Project Structure

```text
dhapp/
├── android/                  # Android native project, manifest, Telecom/Audio/Media/Storage channels (MainActivity.kt)
├── assets/                   # App logo and overspeed alarm audio
├── ios/                      # iOS runner configuration
├── lib/
│   ├── main.dart             # App entry point, Firebase init, MainNavigationScreen & Home Dashboard
│   ├── firebase_options.dart # FlutterFire configuration
│   ├── screens/              # Auth, Driving Mode, Live Route Map, Profile, Voice Assistant, Windshield HUD
│   ├── services/             # AI, Auth, Backup, Call Auto-Responder, Fatigue, Score, Persona, Fuel, Hazard, Media, PDF Encryption, Storage, Export, TTS, Voice Assistant, Waypoint
│   └── widgets/              # LiveRouteMapWidget, StoragePickerDialog
├── test/                     # Unit & widget tests
├── pubspec.yaml              # Dependencies and asset declarations
└── README.md                 # Project documentation
```

---

## Getting Started

### Prerequisites
- Flutter SDK (`^3.11.1` Dart SDK)
- Android Studio / Android SDK (for building Android APK)
- Configured Firebase project (`android/app/google-services.json` and `lib/firebase_options.dart`)

### Install Dependencies & Run Tests
```bash
flutter pub get
flutter analyze
flutter test
```

### Build Android Release APK
```bash
flutter build apk --release
```
The release APK will be generated at `build/app/outputs/flutter-apk/app-release.apk`.
