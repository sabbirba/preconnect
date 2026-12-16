part of 'package:preconnect/pages/ui_kit.dart';

class AppEmptyCard extends StatelessWidget {
  const AppEmptyCard({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: AppGlass.decorate(
        context,
        BoxDecoration(
          borderRadius: BorderRadius.circular(kControlRadius),
          color: AppPalette.card(context).withValues(alpha: 0.35),
          border: Border.all(
            color: AppPalette.textSecondary(context).withValues(alpha: 0.22),
          ),
        ),
      ),
      child: Text(
        message,
        style: TextStyle(
          fontSize: 12,
          color: AppPalette.textSecondary(context),
        ),
      ),
    );
  }
}

class AppErrorState extends StatelessWidget {
  const AppErrorState({
    super.key,
    required this.title,
    required this.message,
    required this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(
              Icons.error_outline_rounded,
              size: 40,
              color: AppPalette.textSecondary(context),
            ),
            const Gap(12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppPalette.textPrimary(context),
              ),
            ),
            const Gap(2),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: AppPalette.textSecondary(context),
              ),
            ),
            const Gap(16),
            AppActionButton(
              onPressed: onRetry,
              icon: Icons.refresh_rounded,
              label: 'Retry',
            ),
          ],
        ),
      ),
    );
  }
}
