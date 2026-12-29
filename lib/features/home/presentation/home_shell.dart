import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/widgets/app_background.dart';
import 'package:memories/core/widgets/glass_bottom_bar.dart';
import 'package:memories/features/albums/presentation/albums_tab.dart';
import 'package:memories/features/cloud_import/presentation/import_progress_sheet.dart';
import 'package:memories/features/favorites/presentation/favorites_tab.dart';
import 'package:memories/features/gallery/presentation/gallery_tab.dart';
import 'package:memories/features/gallery/presentation/selection_controller.dart';
import 'package:memories/features/search/presentation/search_page.dart';
import 'package:memories/features/settings/presentation/settings_page.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({
    super.key,
    this.enableMediaChangeNotify = true,
  });

  final bool enableMediaChangeNotify;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _currentIndex = 0;
  final Set<int> _mountedTabs = {0};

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

  void _openSearch() {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => const SearchPage(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selection = ref.watch(gallerySelectionProvider);

    return PopScope(
      canPop: !selection.active,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && selection.active) {
          ref.read(gallerySelectionProvider.notifier).exit();
        }
      },
      child: CloudImportHost(
        checkPendingOnStart: widget.enableMediaChangeNotify,
        child: AppBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            extendBody: true,
            body: IndexedStack(
              index: _currentIndex,
              children: [
                GalleryTab(
                  onOpenSettings: _openSettings,
                  onOpenSearch: _openSearch,
                  enableMediaChangeNotify: widget.enableMediaChangeNotify,
                ),
                if (_mountedTabs.contains(1))
                  AlbumsTab(
                    onOpenSettings: _openSettings,
                    onOpenSearch: _openSearch,
                  )
                else
                  const SizedBox.shrink(),
                if (_mountedTabs.contains(2))
                  FavoritesTab(
                    onOpenSettings: _openSettings,
                    onOpenSearch: _openSearch,
                  )
                else
                  const SizedBox.shrink(),
              ],
            ),
            bottomNavigationBar: selection.active
                ? null
                : GlassBottomBar(
                    currentIndex: _currentIndex,
                    items: _navItems,
                    onTap: (index) {
                      setState(() {
                        _currentIndex = index;
                        _mountedTabs.add(index);
                      });
                    },
                  ),
          ),
        ),
      ),
    );
  }
}
