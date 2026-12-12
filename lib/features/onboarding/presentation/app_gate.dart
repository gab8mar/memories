import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/theme/theme_mode_controller.dart';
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
  static const _permCacheKey = 'has_media_permission';
  bool? _hasAccess;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final prefs = ref.read(sharedPreferencesProvider);
    if (prefs.getBool(_permCacheKey) == true) {
      _hasAccess = true;
    }
    _checkPermission();
    Future<void>.delayed(const Duration(seconds: 4), () {
      if (mounted) {
        unawaited(ref.read(trashRepositoryProvider).purgeExpired());
      }
    });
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

  Future<void> _savePermissionCache(bool granted) async {
    try {
      await ref.read(sharedPreferencesProvider).setBool(_permCacheKey, granted);
    } catch (_) {
      // Ignore cache failure.
    }
  }

  Future<void> _checkPermission() async {
    try {
      final nativeGranted = await _mediaChannel.invokeMethod<bool>(
        'hasMediaPermission',
      );
      if (nativeGranted == true) {
        unawaited(_savePermissionCache(true));
        if (!mounted) return;
        if (_hasAccess != true) {
          setState(() => _hasAccess = true);
        }
        return;
      }
      if (nativeGranted == false) {
        unawaited(_savePermissionCache(false));
        if (!mounted) return;
        if (_hasAccess != false) {
          setState(() => _hasAccess = false);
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
        unawaited(_savePermissionCache(true));
        if (_hasAccess != true) {
          setState(() => _hasAccess = true);
        }
      } else if (_hasAccess != true) {
        unawaited(_savePermissionCache(false));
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
        onPermissionGranted: () {
          unawaited(_savePermissionCache(true));
          setState(() => _hasAccess = true);
        },
      );
    }
    return const HomeShell();
  }
}
