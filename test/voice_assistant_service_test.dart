import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dhapp/screens/voice_assistant_screen.dart';
import 'package:dhapp/services/voice_assistant_service.dart';
import 'package:dhapp/services/waypoint_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('VoiceAssistantService Wake-Word Detection Tests', () {
    test('Correctly identifies all "Hi DriveIQ" and related wake variations', () {
      expect(VoiceAssistantService.isWakeWord("Hi DriveIQ"), isTrue);
      expect(VoiceAssistantService.isWakeWord("hi driveiq"), isTrue);
      expect(VoiceAssistantService.isWakeWord("hey driveiq"), isTrue);
      expect(VoiceAssistantService.isWakeWord("hello driveiq"), isTrue);
      expect(VoiceAssistantService.isWakeWord("ok driveiq"), isTrue);
      expect(VoiceAssistantService.isWakeWord("hi drive iq"), isTrue);
      expect(VoiceAssistantService.isWakeWord("hey drive iq"), isTrue);
      expect(VoiceAssistantService.isWakeWord("driveiq"), isTrue);
      expect(VoiceAssistantService.isWakeWord("drive iq"), isTrue);
      expect(VoiceAssistantService.isWakeWord("Hey Drive IQ, what's my speed?"), isTrue);
      expect(VoiceAssistantService.isWakeWord("Hi DriveIQ!"), isTrue);
    });

    test('Ignores unrelated conversational speech', () {
      expect(VoiceAssistantService.isWakeWord("hello there"), isFalse);
      expect(VoiceAssistantService.isWakeWord("turn left here"), isFalse);
      expect(VoiceAssistantService.isWakeWord("play some songs"), isFalse);
      expect(VoiceAssistantService.isWakeWord("good morning everyone"), isFalse);
      expect(VoiceAssistantService.isWakeWord("how are you doing"), isFalse);
    });
  });

  group('VoiceAssistantService Google Assistant Action Execution Tests', () {
    final service = VoiceAssistantService.instance;

    test('Processes Navigation and Location Commands', () async {
      final navRes = await service.executeGoogleAssistantTask("navigate to Connaught Place");
      expect(navRes.spokenReply, contains("Navigating to Connaught Place"));
      expect(navRes.displayTitle, contains("Connaught Place"));

      final dirRes = await service.executeGoogleAssistantTask("directions to Airport");
      expect(dirRes.spokenReply, contains("Navigating to Airport"));

      final nearestRes = await service.executeGoogleAssistantTask("find nearest petrol pump");
      expect(nearestRes.spokenReply, contains("nearest petrol pump"));
      expect(nearestRes.spokenReply, contains("DriveIQ route map"));
    });

    test('Sets In-App Waypoints for Home and Nearest Petrol Pump', () async {
      MapWaypoint? setWaypoint;
      service.delegateSetWaypointAndOpenMap = (wp) => setWaypoint = wp;

      final homeRes = await service.executeGoogleAssistantTask("navigate home");
      expect(homeRes.spokenReply, contains("waypoint to Home"));
      expect(homeRes.spokenReply, contains("DriveIQ route map"));
      expect(setWaypoint, isNotNull);
      expect(setWaypoint!.category, equals('home'));
      expect(WaypointService.activeWaypoint, isNotNull);

      final petrolRes = await service.executeGoogleAssistantTask("nearest petrol pump");
      expect(petrolRes.spokenReply, contains("nearest petrol pump"));
      expect(petrolRes.spokenReply, contains("DriveIQ route map"));
      expect(setWaypoint!.category, equals('petrol_pump'));
      expect(WaypointService.activeWaypoint!.category, equals('petrol_pump'));
    });

    test('Processes Phone Call Commands', () async {
      final dialRes = await service.executeGoogleAssistantTask("call 9876543210");
      expect(dialRes.spokenReply, contains("9876543210"));
      expect(dialRes.displayTitle, contains("9876543210"));

      final emptyCallRes = await service.executeGoogleAssistantTask("call");
      expect(emptyCallRes.spokenReply, contains("dialer"));
    });

    test('Processes Messaging and WhatsApp Commands', () async {
      final smsRes = await service.executeGoogleAssistantTask("send message to Kunal saying on my way");
      expect(smsRes.spokenReply, contains("Kunal"));
      expect(smsRes.displaySubtitle, contains("on my way"));

      final waRes = await service.executeGoogleAssistantTask("whatsapp Kunal saying reaching in 5 mins");
      expect(waRes.spokenReply, contains("WhatsApp"));
    });

    test('Processes Media Playback Commands', () async {
      final pauseRes = await service.executeGoogleAssistantTask("pause music");
      expect(pauseRes.spokenReply, contains("Pausing"));

      final nextRes = await service.executeGoogleAssistantTask("next song");
      expect(nextRes.spokenReply, contains("next track"));

      final prevRes = await service.executeGoogleAssistantTask("previous song");
      expect(prevRes.spokenReply, contains("previous track"));

      final playRes = await service.executeGoogleAssistantTask("play music");
      expect(playRes.spokenReply, contains("Playing music"));

      final spotRes = await service.executeGoogleAssistantTask("open spotify");
      expect(spotRes.spokenReply, contains("Spotify"));

      final ytRes = await service.executeGoogleAssistantTask("open youtube music");
      expect(ytRes.spokenReply, contains("YouTube Music"));
    });

    test('Processes DriveIQ In-App Vehicle & HUD Controls', () async {
      bool tripStarted = false;
      bool tripEnded = false;
      bool hudOpened = false;
      bool mapOpened = false;
      int? navigatedTab;
      double speedLimitSet = 0.0;

      service.delegateStartTrip = () => tripStarted = true;
      service.delegateStopTrip = () => tripEnded = true;
      service.delegateOpenHud = () => hudOpened = true;
      service.delegateOpenRouteMap = () => mapOpened = true;
      service.delegateNavigateTab = (tab) => navigatedTab = tab;
      service.delegateSetSpeedLimit = (limit) => speedLimitSet = limit;
      service.delegateGetCurrentSpeed = () => 48.5;

      final startRes = await service.executeGoogleAssistantTask("start trip");
      expect(startRes.spokenReply, contains("Trip started"));
      expect(tripStarted, isTrue);

      final stopRes = await service.executeGoogleAssistantTask("stop trip");
      expect(stopRes.spokenReply, contains("Trip ended"));
      expect(tripEnded, isTrue);

      final hudRes = await service.executeGoogleAssistantTask("open hud");
      expect(hudRes.spokenReply, contains("Windshield HUD"));
      expect(hudOpened, isTrue);

      final mapRes = await service.executeGoogleAssistantTask("open route map");
      expect(mapRes.spokenReply, contains("Live Route Map"));
      expect(mapOpened, isTrue);

      final speedRes = await service.executeGoogleAssistantTask("what is my current speed");
      expect(speedRes.spokenReply, contains("49 kilometers per hour"));

      final mySpeedRes = await service.executeGoogleAssistantTask("what is my speed");
      expect(mySpeedRes.displayTitle, equals("Speed Telemetry"));
      expect(mySpeedRes.spokenReply, contains("49 kilometers per hour"));

      final limitRes = await service.executeGoogleAssistantTask("set speed limit to 80");
      expect(limitRes.spokenReply, contains("80 kilometers per hour"));
      expect(speedLimitSet, equals(80.0));

      await service.executeGoogleAssistantTask("go to home");
      expect(navigatedTab, equals(0));

      await service.executeGoogleAssistantTask("driving mode");
      expect(navigatedTab, equals(1));

      await service.executeGoogleAssistantTask("open profile");
      expect(navigatedTab, equals(3));
    });

    test('Processes Utility & Knowledge Commands', () async {
      final timeRes = await service.executeGoogleAssistantTask("what time is it");
      expect(timeRes.spokenReply, contains(":"));
      expect(timeRes.displaySubtitle, contains("Time"));

      final dateRes = await service.executeGoogleAssistantTask("what is today's date");
      expect(dateRes.spokenReply, contains("Today is"));

      final weatherRes = await service.executeGoogleAssistantTask("what is the weather");
      expect(weatherRes.spokenReply, contains("weather"));

      final jokeRes = await service.executeGoogleAssistantTask("tell me a joke");
      expect(jokeRes.spokenReply.length, greaterThan(10));
      expect(jokeRes.displayTitle, equals("Driving Humor"));

      final idRes = await service.executeGoogleAssistantTask("who are you");
      expect(idRes.spokenReply, contains("DriveIQ"));
    });

    test('runTextCommand updates lastResult and currentSpokenText', () async {
      final res = await service.runTextCommand(
        "tell me a joke",
        speakReply: false,
      );
      expect(service.currentSpokenText, equals("tell me a joke"));
      expect(service.lastResult, isNotNull);
      expect(service.lastResult!.displayTitle, equals("Driving Humor"));
      expect(res.displayTitle, equals("Driving Humor"));
    });

    test('findBestContactMatch resolves exact/partial names and rejects missing contacts', () {
      final contacts = [
        Contact(displayName: ''),
        Contact(
          displayName: 'Rahul Sharma',
          name: Name(first: 'Rahul', last: 'Sharma'),
          phones: [Phone('9876543210')],
        ),
        Contact(
          displayName: 'Kunal Rajput',
          name: Name(first: 'Kunal', last: 'Rajput'),
          phones: [Phone('9998887776')],
        ),
      ];

      expect(
        VoiceAssistantService.findBestContactMatch(contacts, 'kunal')?.displayName,
        equals('Kunal Rajput'),
      );
      expect(
        VoiceAssistantService.findBestContactMatch(contacts, 'Rahul Sharma')?.displayName,
        equals('Rahul Sharma'),
      );
      expect(
        VoiceAssistantService.findBestContactMatch(contacts, 'Unknown Person'),
        isNull,
      );
      expect(
        VoiceAssistantService.findBestContactMatch(contacts, '   '),
        isNull,
      );
    });

    test('Home waypoint sets to 0 m at current position and ignores unconfirmed legacy 2.2km offset', () async {
      // Simulate legacy unconfirmed home coordinates saved by older version
      SharedPreferences.setMockInitialValues({
        'home_latitude': 30.7473,
        'home_longitude': 76.7954,
      });

      final atHouse = Position(
        latitude: 28.6139,
        longitude: 77.2090,
        timestamp: DateTime(2026, 11, 26),
        accuracy: 10,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      );

      service.delegateGetCurrentPosition = () => atHouse;
      final res = await service.executeGoogleAssistantTask('navigate home');
      expect(res.displayTitle, contains('At Home'));
      expect(res.spokenReply, contains('currently at Home'));
      expect(WaypointService.activeWaypoint!.distanceKm, lessThan(0.05));
      expect(WaypointService.activeWaypoint!.position.latitude, closeTo(28.6139, 0.0001));
      expect(WaypointService.activeWaypoint!.position.longitude, closeTo(77.2090, 0.0001));

      // Cleanup delegate
      service.delegateGetCurrentPosition = null;
    });

    test('pickClosestFuelFromElements selects real nearest petrol pump over distant one', () {
      final elements = [
        {
          'type': 'node',
          'lat': 28.6320, // ~2.0 km north
          'lon': 77.2090,
          'tags': {'name': 'Far Highway Fuel'},
        },
        {
          'type': 'way',
          'center': {'lat': 28.6160, 'lon': 77.2095}, // ~240 m away
          'tags': {'brand': 'HP'},
        },
      ];

      final closest = WaypointService.pickClosestFuelFromElements(
        elements,
        28.6139,
        77.2090,
      );

      expect(closest, isNotNull);
      expect(closest!.title, equals('HP Petrol Pump'));
      expect(closest.distanceKm, lessThan(0.35));
      expect(closest.isEstimated, isFalse);
    });
  });

  group('VoiceAssistantScreen Widget Tests', () {
    testWidgets('Quick capability chips update UI and execute delegates', (tester) async {
      final service = VoiceAssistantService.instance;
      bool tripStarted = false;
      bool hudOpened = false;
      bool routeMapOpened = false;

      service.delegateStartTrip = () => tripStarted = true;
      service.delegateOpenHud = () => hudOpened = true;
      service.delegateOpenRouteMap = () => routeMapOpened = true;
      service.delegateGetCurrentSpeed = () => 62.0;

      await tester.pumpWidget(
        MaterialApp(
          home: VoiceAssistantScreen(onNavigateToTab: (_) {}),
        ),
      );
      await tester.pump();

      // Tap Start Trip
      await tester.ensureVisible(find.text('🚗 Start Trip'));
      await tester.tap(find.text('🚗 Start Trip'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tripStarted, isTrue);
      expect(find.text('Trip Started'), findsOneWidget);

      // Tap Windshield HUD
      await tester.ensureVisible(find.text('🪞 Windshield HUD'));
      await tester.tap(find.text('🪞 Windshield HUD'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(hudOpened, isTrue);
      expect(find.text('Windshield HUD Mode'), findsOneWidget);

      // Tap Route Map
      await tester.ensureVisible(find.text('🗺️ Route Map'));
      await tester.tap(find.text('🗺️ Route Map'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(routeMapOpened, isTrue);
      expect(find.text('Live Route Map'), findsOneWidget);

      // Tap What time is it?
      await tester.ensureVisible(find.text('⏰ What time is it?'));
      await tester.tap(find.text('⏰ What time is it?'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Current Local Time'), findsOneWidget);

      // Tap Tell me a joke
      await tester.ensureVisible(find.text('😂 Tell me a joke'));
      await tester.tap(find.text('😂 Tell me a joke'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Driving Humor'), findsOneWidget);

      // Tap My Speed
      await tester.ensureVisible(find.text('⚡ My Speed'));
      await tester.tap(find.text('⚡ My Speed'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Speed Telemetry'), findsOneWidget);
      expect(find.text('62.0 km/h'), findsOneWidget);

      // Tap Send SMS -> shows recipient + message dialog
      await tester.ensureVisible(find.text('💬 Send SMS'));
      await tester.tap(find.text('💬 Send SMS'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('To whom do you want to send? (Enter contact name)'), findsOneWidget);
      expect(find.text('What is the message?'), findsOneWidget);

      // Verify validation error when tapping Send SMS with empty inputs
      await tester.tap(find.text('Send SMS').last);
      await tester.pump();
      expect(find.text('Please enter a contact name.'), findsOneWidget);

      // Enter contact name only -> prompts for message
      await tester.enterText(find.byType(TextField).first, 'Kunal');
      await tester.tap(find.text('Send SMS').last);
      await tester.pump();
      expect(find.text('Please enter the message you want to send.'), findsOneWidget);

      // Dismiss dialog and clean up widget tree + dispose timer
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
