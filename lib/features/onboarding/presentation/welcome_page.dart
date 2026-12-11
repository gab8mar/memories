import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:photo_manager/photo_manager.dart';

class WelcomePage extends StatefulWidget {
  const WelcomePage({
    super.key,
    required this.onPermissionGranted,
  });

  final VoidCallback onPermissionGranted;

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  bool _requesting = false;
  bool _denied = false;

  Future<void> _requestPermission() async {
    if (_requesting) return;
    setState(() => _requesting = true);
    try {
      final state = await PhotoManager.requestPermissionExtend();
      if (!mounted) return;
      if (state.hasAccess) {
        widget.onPermissionGranted();
      } else {
        setState(() {
          _denied = true;
          _requesting = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _denied = true;
        _requesting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            children: [
              const Spacer(flex: 2),
              ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Image.asset(
                  'assets/branding/logo.png',
                  width: 96,
                  height: 96,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 28),
              Text(
                'Memories',
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.8,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Tus recuerdos. Sin conexión. Sin esperas.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: p.textSecondary,
                  fontSize: 15,
                  height: 1.4,
                ),
              ),
              const Spacer(flex: 3),
              if (_denied) ...[
                Text(
                  'Se necesita acceso a tus fotos y videos para mostrar tu galería local.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
              ],
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.bg,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(26),
                    ),
                  ),
                  onPressed: _requesting ? null : _requestPermission,
                  child: _requesting
                      ? CupertinoActivityIndicator(color: p.bg)
                      : Text(
                          _denied ? 'Intentar de nuevo' : 'Permitir acceso',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
              if (_denied) ...[
                const SizedBox(height: 10),
                CupertinoButton(
                  onPressed: PhotoManager.openSetting,
                  child: Text(
                    'Abrir ajustes del sistema',
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 28),
            ],
          ),
        ),
      ),
    );
  }
}
