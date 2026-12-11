import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/widgets/empty_state.dart';
import 'package:memories/core/widgets/glass_bottom_bar.dart';
import 'package:memories/core/widgets/large_title_header.dart';
import 'package:memories/features/settings/presentation/settings_page.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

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
    final p = AppPalette.of(context);
    return Scaffold(
      backgroundColor: p.bg,
      extendBody: true,
      body: IndexedStack(
        index: _currentIndex,
        children: [
          _TabPlaceholder(
            title: 'Fotos',
            icon: CupertinoIcons.photo_on_rectangle,
            emptyTitle: 'Tus fotos aparecerán aquí',
            emptySubtitle:
                'En la siguiente fase cargaremos tu galería local instantáneamente.',
            onOpenSettings: _openSettings,
          ),
          _TabPlaceholder(
            title: 'Álbumes',
            icon: CupertinoIcons.rectangle_stack,
            emptyTitle: 'Tus álbumes',
            emptySubtitle:
                'Aquí verás las carpetas de fotos y videos de tu dispositivo.',
            onOpenSettings: _openSettings,
          ),
          _TabPlaceholder(
            title: 'Favoritos',
            icon: CupertinoIcons.heart,
            emptyTitle: 'Aún no tienes favoritos',
            emptySubtitle:
                'Marca tus recuerdos preferidos para encontrarlos al instante.',
            onOpenSettings: _openSettings,
          ),
        ],
      ),
      bottomNavigationBar: GlassBottomBar(
        currentIndex: _currentIndex,
        items: _navItems,
        onTap: (index) => setState(() => _currentIndex = index),
      ),
    );
  }
}

class _TabPlaceholder extends StatelessWidget {
  const _TabPlaceholder({
    required this.title,
    required this.icon,
    required this.emptyTitle,
    required this.emptySubtitle,
    required this.onOpenSettings,
  });

  final String title;
  final IconData icon;
  final String emptyTitle;
  final String emptySubtitle;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return CustomScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        LargeTitleHeader(
          title: title,
          trailing: IconButton(
            tooltip: 'Ajustes',
            onPressed: onOpenSettings,
            icon: Icon(
              CupertinoIcons.gear,
              color: p.textSecondary,
              size: 22,
            ),
          ),
        ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 92),
            child: EmptyState(
              icon: icon,
              title: emptyTitle,
              subtitle: emptySubtitle,
            ),
          ),
        ),
      ],
    );
  }
}
