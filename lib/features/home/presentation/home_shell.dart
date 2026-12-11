import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/widgets/app_background.dart';
import 'package:memories/core/widgets/glass_bottom_bar.dart';
import 'package:memories/features/albums/presentation/albums_tab.dart';
import 'package:memories/features/favorites/presentation/favorites_tab.dart';
import 'package:memories/features/gallery/presentation/gallery_tab.dart';
import 'package:memories/features/settings/presentation/settings_page.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    this.enableMediaChangeNotify = true,
  });

  final bool enableMediaChangeNotify;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _currentIndex = 0;

  static const _navItems = [
    GlassNavItem(
      icon: CupertinoIcons.photo_on_rectangle,
      activeIcon: CupertinoIcons.photo_fill_on_rectangle_fill,
      label: 'Fotos',
    ),
    GlassNavItem(
      icon: CupertinoIcons.rectangle_stack,
      activeIcon: CupertinoIcons.rectangle_stack_fill,
      label: 'Álbumes',
    ),
    GlassNavItem(
      icon: CupertinoIcons.heart,
      activeIcon: CupertinoIcons.heart_fill,
      label: 'Favoritos',
    ),
  ];

  void _openSettings() {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => const SettingsPage(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBody: true,
        body: IndexedStack(
          index: _currentIndex,
          children: [
            GalleryTab(
              onOpenSettings: _openSettings,
              enableMediaChangeNotify: widget.enableMediaChangeNotify,
            ),
            AlbumsTab(onOpenSettings: _openSettings),
            FavoritesTab(onOpenSettings: _openSettings),
          ],
        ),
        bottomNavigationBar: GlassBottomBar(
          currentIndex: _currentIndex,
          items: _navItems,
          onTap: (index) => setState(() => _currentIndex = index),
        ),
      ),
    );
  }
}
