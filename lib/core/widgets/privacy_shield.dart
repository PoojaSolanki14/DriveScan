import 'package:drivescan/app/theme.dart';
import 'package:drivescan/core/widgets/app_mark.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Covers the app while it is in the background on iOS.
///
/// iOS snapshots the screen for the app switcher the moment the app goes
/// inactive, so without this the last document viewed is visible to anyone
/// flicking through open apps. Android gets the same protection natively
/// from FLAG_SECURE (see MainActivity), and is excluded here on purpose:
/// Android also reports `inactive` whenever a system sheet — the Google
/// account picker, a permission prompt — is on top, and covering the app
/// behind those would look broken.
class PrivacyShield extends StatefulWidget {
  const PrivacyShield({required this.child, super.key});

  final Widget child;

  @override
  State<PrivacyShield> createState() => _PrivacyShieldState();
}

class _PrivacyShieldState extends State<PrivacyShield>
    with WidgetsBindingObserver {
  bool _obscured = false;

  bool get _enabled => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    if (_enabled) {
      WidgetsBinding.instance.addObserver(this);
    }
  }

  @override
  void dispose() {
    if (_enabled) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bool obscure = state != AppLifecycleState.resumed;
    if (obscure != _obscured) {
      setState(() => _obscured = obscure);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      children: <Widget>[
        widget.child,
        if (_obscured)
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: AppPalette.of(context).brandGradient,
              ),
              child: const Center(child: AppMark(size: 88, onBrand: true)),
            ),
          ),
      ],
    );
  }
}
