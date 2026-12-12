import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/features/home/presentation/home_shell.dart';
import 'package:memories/features/onboarding/presentation/welcome_page.dart';
import 'package:memories/features/trash/data/trash_repository.dart';
import 'package:photo_manager/photo_manager.dart';

class AppGate extends ConsumerStatefulWidget {
  const AppGate({super.key});

  @override
  ConsumerState<AppGate> createState() => _AppGateState();
}

class _AppGateState extends ConsumerState<AppGate> with WidgetsBindingObserver {
  static const _mediaChannel = MethodChannel('com.gab8mar.memories/media');
  bool? _hasAccess;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermission();
    unawaited(ref.read(trashRepositoryProvider).purgeExpired());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermission();
    }
  }

  Future<void> _checkPermission() async {
    try {
      final nativeGranted = await _mediaChannel.invokeMethod<bool>(
        'hasMediaPermission',
      );
      if (nativeGranted == true) {
        if (!mounted) return;
        if (_hasAccess != true) {
          setState(() => _hasAccess = true);
        }
        return;
      }
    } catch (_) {
      // Fallback to photo_manager check if native channel is unavailable.
    }

    try {
      final state = await PhotoManager.getPermissionState(
        requestOption: const PermissionRequestOption(),
      );
      if (!mounted) return;
      if (state.hasAccess) {
        if (_hasAccess != true) {
          setState(() => _hasAccess = true);
        }
      } else if (_hasAccess != true) {
        setState(() => _hasAccess = false);
      }
    } catch (_) {
      if (!mounted) return;
      if (_hasAccess == null) {
        setState(() => _hasAccess = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final hasAccess = _hasAccess;
    if (hasAccess == null) {
      return Scaffold(backgroundColor: p.bg);
    }
    if (!hasAccess) {
      return WelcomePage(
        onPermissionGranted: () => setState(() => _hasAccess = true),
      );
    }
    return const HomeShell();
  }
}
