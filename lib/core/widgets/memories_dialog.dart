import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:memories/core/theme/app_colors.dart';

class MemoriesDialogAction {
  const MemoriesDialogAction({
    required this.label,
    required this.onPressed,
    this.isPrimary = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool isPrimary;
}

Future<T?> showMemoriesDialog<T>({
  required BuildContext context,
  required String title,
  required String message,
  required List<MemoriesDialogAction> actions,
  bool barrierDismissible = true,
}) {
  final p = AppPalette.of(context);
  return showCupertinoDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (dialogContext) => CupertinoAlertDialog(
      title: Text(
        title,
        style: TextStyle(
          color: p.textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          message,
          style: TextStyle(
            color: p.textSecondary,
            fontSize: 13.5,
            height: 1.35,
          ),
        ),
      ),
      actions: [
        for (final action in actions)
          CupertinoDialogAction(
            isDefaultAction: action.isPrimary,
            onPressed: action.onPressed,
            child: Text(
              action.label,
              style: TextStyle(
                color: action.isPrimary ? p.textPrimary : p.textSecondary,
                fontWeight: action.isPrimary
                    ? FontWeight.w600
                    : FontWeight.w400,
              ),
            ),
          ),
      ],
    ),
  );
}
