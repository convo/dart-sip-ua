import 'package:sip_ua/src/config.dart' as config;
import 'package:sip_ua/src/constants.dart';
import 'package:sip_ua/src/event_manager/event_manager.dart';
import 'package:sip_ua/src/event_manager/internal_events.dart';
import 'package:sip_ua/src/rtc_session.dart';
import 'package:sip_ua/src/rtc_session/dtmf.dart' show DTMF;
import 'package:sip_ua/src/rtc_session/info.dart';
import 'package:sip_ua/src/sip_message.dart';
import 'package:sip_ua/src/transports/websocket_interface.dart';
import 'package:sip_ua/src/ua.dart' show UA;
import 'package:sip_ua/src/uri.dart';
import 'package:test/test.dart';

/// Keeps the handlers the in-dialog request was sent with, so a test can
/// play the transaction's outcome back without a dialog or a socket.
class _CapturingSession extends RTCSession {
  _CapturingSession(UA ua) : super(ua);

  EventManager? handlers;

  @override
  OutgoingRequest sendRequest(SipMethod method,
      [Map<String, dynamic>? options]) {
    handlers = options!['eventHandlers'] as EventManager;

    return OutgoingRequest(method, URI.parse('sip:100@127.0.0.1'), ua);
  }
}

/// URSA-10997: a DTMF tone or an INFO sent into a half-open SIP socket while
/// the network was down failed later, when the socket finally closed, and
/// that failure ended the whole call. An INFO that fails says nothing about
/// the session (RFC 6086); only a dialog error (408/481 response) does.
void main() {
  late UA ua;
  late _CapturingSession session;

  setUp(() {
    final config.Settings settings = config.Settings()
      ..sockets = <WebSocketInterface>[
        WebSocketInterface('ws://127.0.0.1:5070/sip', messageDelay: 0),
      ]
      ..authorization_user = '100'
      ..password = '100'
      ..uri = 'sip:100@127.0.0.1';

    ua = UA(settings);
    session = _CapturingSession(ua)..debugSetStatus(C.STATUS_CONFIRMED);
  });

  group('a DTMF tone over INFO that fails', () {
    void sendTone() => DTMF(session).send('1', <String, dynamic>{
          'duration': 100,
          'interToneGap': 500,
        });

    test('on a transport error keeps the call', () {
      sendTone();
      session.handlers!.emit(EventOnTransportError());

      expect(session.isEnded(), isFalse);
    });

    test('on a request timeout keeps the call', () {
      sendTone();
      session.handlers!.emit(EventOnRequestTimeout());

      expect(session.isEnded(), isFalse);
    });

    test('tells its own listener it failed', () {
      bool failed = false;
      final EventManager listener = EventManager()
        ..on(EventOnFialed(), (EventOnFialed _) => failed = true);

      DTMF(session).send('1', <String, dynamic>{
        'duration': 100,
        'interToneGap': 500,
        'eventHandlers': listener,
      });
      session.handlers!.emit(EventOnTransportError());

      expect(failed, isTrue);
    });
  });

  group('an INFO that fails', () {
    void sendInfo() => Info(session).send(
          'application/json',
          '{}',
          <String, dynamic>{},
        );

    test('on a transport error keeps the call', () {
      sendInfo();
      session.handlers!.emit(EventOnTransportError());

      expect(session.isEnded(), isFalse);
    });

    test('on a request timeout keeps the call', () {
      sendInfo();
      session.handlers!.emit(EventOnRequestTimeout());

      expect(session.isEnded(), isFalse);
    });
  });

  group('UA.reconnectTransport', () {
    test('is safe on a UA that never connected', () {
      expect(() => ua.reconnectTransport(), returnsNormally);
    });

    test('does nothing once the UA was stopped by the user', () {
      ua.stop();

      expect(() => ua.reconnectTransport(), returnsNormally);
    });
  });
}
