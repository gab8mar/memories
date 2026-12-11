import 'dart:async';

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
    if (state == AppLifecycleState.resumed && _hasAccess != true) {
      _checkPermission();
    }
  }

  Future<void> _checkPermission() async {
    try {
      final state = await PhotoManager.getPermissionState(
        requestOption: const PermissionRequestOption(),
      );
      if (!mounted) return;
      setState(() => _hasAccess = state.hasAccess);
    } catch (_) {
      if (!mounted) return;
      setState(() => _hasAccess = false);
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
