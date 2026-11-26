import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dhapp/services/call_auto_responder_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CallAutoResponderService.resetForTesting(drivingModeActive: true);
  });

  tearDown(() {
    CallAutoResponderService.resetForTesting(drivingModeActive: false);
  });

  group('CallAutoResponderService Driving Call Flow Tests', () {
    test('First incoming call sends exact driving SMS and cuts the call', () async {
      final sentSms = <Map<String, String>>[];
      int callCutCount = 0;
      int answerCount = 0;

      CallAutoResponderService.smsSenderOverride = (to, msg) async {
        sentSms.add({'to': to, 'message': msg});
      };
      CallAutoResponderService.endCallOverride = () async {
        callCutCount++;
        return true;
      };
      CallAutoResponderService.autoAnswerOverride = () async {
        answerCount++;
        return 'speaker';
      };

      final action = await CallAutoResponderService.handleIncomingCall('+91 9876543210');

      expect(action, equals('sms_and_cut'));
      expect(callCutCount, equals(1));
      expect(answerCount, equals(0));
      expect(sentSms.length, equals(1));
      expect(sentSms.first['to'], equals('+91 9876543210'));
      expect(
        sentSms.first['message'],
        equals("I am currently driving. Please call later or reply with 'URGENT' if it is urgent."),
      );
    });

    test('Duplicate ringing broadcasts for same call do not auto-answer on first call', () async {
      int callCutCount = 0;
      int answerCount = 0;
      DateTime fakeNow = DateTime(2026, 11, 26, 17, 30, 0);
      CallAutoResponderService.clock = () => fakeNow;
      CallAutoResponderService.smsSenderOverride = (_, _) async {};
      CallAutoResponderService.endCallOverride = () async {
        callCutCount++;
        return true;
      };
      CallAutoResponderService.autoAnswerOverride = () async {
        answerCount++;
        return 'speaker';
      };

      final first = await CallAutoResponderService.handleIncomingCall('9876543210');
      fakeNow = fakeNow.add(const Duration(milliseconds: 200));
      final duplicate = await CallAutoResponderService.handleIncomingCall('+919876543210');

      expect(first, equals('sms_and_cut'));
      expect(duplicate, equals('ignored_duplicate'));
      expect(callCutCount, equals(1));
      expect(answerCount, equals(0));
    });

    test('Second call within < 5 minutes automatically picks up on speaker or bluetooth', () async {
      int callCutCount = 0;
      int answerCount = 0;
      String mockRoute = 'speaker';
      DateTime fakeNow = DateTime(2026, 11, 26, 17, 30, 0);

      CallAutoResponderService.clock = () => fakeNow;
      CallAutoResponderService.smsSenderOverride = (_, _) async {};
      CallAutoResponderService.endCallOverride = () async {
        callCutCount++;
        return true;
      };
      CallAutoResponderService.autoAnswerOverride = () async {
        answerCount++;
        return mockRoute;
      };

      // 1st call -> SMS + cut
      final first = await CallAutoResponderService.handleIncomingCall('9876543210');
      expect(first, equals('sms_and_cut'));
      CallAutoResponderService.notifyCallEndedForTesting();

      // 2nd call 2 minutes later (< 5 minutes) -> auto-picks up on speaker
      fakeNow = fakeNow.add(const Duration(minutes: 2));
      final second = await CallAutoResponderService.handleIncomingCall('+919876543210');
      expect(second, equals('answered_speaker'));
      expect(callCutCount, equals(1));
      expect(answerCount, equals(1));
      CallAutoResponderService.notifyCallEndedForTesting();

      // When Bluetooth is connected, repeat call routes directly to Bluetooth
      mockRoute = 'bluetooth';
      fakeNow = fakeNow.add(const Duration(minutes: 1));
      final third = await CallAutoResponderService.handleIncomingCall('9876543210');
      expect(third, equals('answered_bluetooth'));
      expect(answerCount, equals(2));
    });

    test('Call after 5 minutes or more resets window and sends SMS + cuts call again', () async {
      int callCutCount = 0;
      int answerCount = 0;
      DateTime fakeNow = DateTime(2026, 11, 26, 17, 30, 0);

      CallAutoResponderService.clock = () => fakeNow;
      CallAutoResponderService.smsSenderOverride = (_, _) async {};
      CallAutoResponderService.endCallOverride = () async {
        callCutCount++;
        return true;
      };
      CallAutoResponderService.autoAnswerOverride = () async {
        answerCount++;
        return 'speaker';
      };

      await CallAutoResponderService.handleIncomingCall('9876543210');
      CallAutoResponderService.notifyCallEndedForTesting();

      // 5 minutes later (not < 5 minutes) -> treated as fresh 1st call
      fakeNow = fakeNow.add(const Duration(minutes: 5));
      final afterFiveMin = await CallAutoResponderService.handleIncomingCall('9876543210');

      expect(afterFiveMin, equals('sms_and_cut'));
      expect(callCutCount, equals(2));
      expect(answerCount, equals(0));
    });

    test('Ignores incoming calls when trip / driving mode is inactive', () async {
      CallAutoResponderService.resetForTesting(drivingModeActive: false);
      final res = await CallAutoResponderService.handleIncomingCall('9876543210');
      expect(res, equals('ignored_inactive'));
    });
  });
}

