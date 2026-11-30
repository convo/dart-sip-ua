import 'package:sip_ua/sip_ua.dart';
import 'package:sip_ua/src/constants.dart' as DartSIP_C;
import 'package:sip_ua/src/event_manager/event_manager.dart';
import 'package:sip_ua/src/registrator.dart' show UnHandledResponse;
import 'package:sip_ua/src/ua.dart' show UA;
import 'package:test/test.dart';

class _Listener implements SipUaHelperListener {
  final List<RegistrationStateEnum?> registrations = [];
  final List<TransportStateEnum> transports = [];

  @override
  void registrationStateChanged(RegistrationState state) =>
      registrations.add(state.state);

  @override
  void transportStateChanged(TransportState state) =>
      transports.add(state.state);

  @override
  void callStateChanged(Call call, CallState state) {}

  @override
  void onNewMessage(SIPMessageRequest msg) {}

  @override
  void onNewNotify(Notify ntf) {}
}

/// URSA-10994: registering again replaces the UA, and the replaced one kept
/// reporting through the helper. Its REGISTER, stuck on a socket the network
/// had dropped, failed with "Connection Error" when it was stopped, and that
/// failure was taken for the new registration's result: Join failed with
/// "Unknown SIP registration failure" while the new UA was registered.
void main() {
  late SIPUAHelper helper;
  late _Listener listener;

  UaSettings settings() => UaSettings()
    ..webSocketUrl = 'ws://127.0.0.1:1/sip'
    ..uri = 'sip:100@127.0.0.1'
    ..authorizationUser = '100'
    ..password = '100'
    ..register = false;

  void failRegistration(UA ua) => ua.registrationFailed(
        response: UnHandledResponse(
          500,
          DartSIP_C.CausesType.CONNECTION_ERROR,
        ),
        cause: DartSIP_C.CausesType.CONNECTION_ERROR,
      );

  setUp(() {
    helper = SIPUAHelper();
    listener = _Listener();
    helper.addSipUaHelperListener(listener);
  });

  tearDown(() => helper.stop());

  group('a replaced UA', () {
    late UA replaced;
    late UA current;

    setUp(() {
      helper.start(settings());
      replaced = helper.debugUa!;
      helper.start(settings());
      current = helper.debugUa!;
      listener.registrations.clear();
      listener.transports.clear();
    });

    test('is not the current one', () {
      expect(identical(replaced, current), isFalse);
    });

    test('a registration failure of it is not reported', () {
      failRegistration(replaced);

      expect(listener.registrations, isEmpty);
    });

    test('its unregister is not reported', () {
      replaced.unregistered(cause: DartSIP_C.CausesType.CONNECTION_ERROR);

      expect(listener.registrations, isEmpty);
    });

    test('its socket closing is not reported', () {
      replaced.emit(EventSocketDisconnected(
        cause: ErrorCause(cause: 'error', reason_phrase: 'closed'),
      ));

      expect(listener.transports, isEmpty);
    });

    test('a registration failure of the current UA is still reported', () {
      failRegistration(current);

      expect(
        listener.registrations,
        [RegistrationStateEnum.REGISTRATION_FAILED],
      );
    });
  });
}
