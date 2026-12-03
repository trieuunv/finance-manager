import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../data/services/google_sign_in_service.dart';
import '../../core/localization/app_strings.dart';
import 'google_sign_in_web_button_stub.dart'
    if (dart.library.js_interop) 'google_sign_in_web_button_web.dart'
    as web_button;

class GoogleSignInButton extends StatefulWidget {
  const GoogleSignInButton({
    super.key,
    required this.onIdToken,
    this.onError,
    this.busy = false,
  });

  final Future<void> Function(String idToken) onIdToken;
  final ValueChanged<Object>? onError;
  final bool busy;

  static bool get isPlatformSupported =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  State<GoogleSignInButton> createState() => _GoogleSignInButtonState();
}

class _GoogleSignInButtonState extends State<GoogleSignInButton> {
  StreamSubscription<GoogleSignInAuthenticationEvent>? _events;
  bool _ready = false;
  Object? _initializationError;

  @override
  void initState() {
    super.initState();
    if (GoogleSignInButton.isPlatformSupported) _initialize();
  }

  Future<void> _initialize() async {
    try {
      await GoogleSignInService.initialize();
      if (kIsWeb) {
        _events = GoogleSignInService.instance.authenticationEvents.listen((
          event,
        ) {
          try {
            final token = GoogleSignInService.tokenFromEvent(event);
            if (token != null) unawaited(widget.onIdToken(token));
          } catch (error) {
            widget.onError?.call(error);
          }
        }, onError: (Object error) => widget.onError?.call(error));
      }
      if (mounted) setState(() => _ready = true);
    } catch (error) {
      if (mounted) setState(() => _initializationError = error);
    }
  }

  @override
  void dispose() {
    _events?.cancel();
    super.dispose();
  }

  Future<void> _signIn() async {
    try {
      await widget.onIdToken(await GoogleSignInService.authenticate());
    } catch (error) {
      widget.onError?.call(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!GoogleSignInButton.isPlatformSupported) return const SizedBox.shrink();
    if (_initializationError != null) {
      return Text('Google Sign-In: $_initializationError');
    }
    if (!_ready) {
      return const Center(child: CircularProgressIndicator());
    }
    if (kIsWeb) return web_button.googleSignInWebButton();
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: OutlinedButton.icon(
        onPressed: widget.busy ? null : _signIn,
        icon: const Text(
          'G',
          style: TextStyle(
            color: Color(0xFF4285F4),
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        label: Text(context.tr('Tiếp tục với Google')),
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}
