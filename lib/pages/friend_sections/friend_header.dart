import 'dart:convert';

import 'package:preconnect/api/api_config.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/model/friend_schedule.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/cached_image.dart';

class FriendHeaderCard extends StatelessWidget {
  const FriendHeaderCard({
    super.key,
    required this.friend,
    this.onDelete,
    this.displayName,
    this.subtitle,
    this.isFavorite = false,
    this.onToggleFavorite,
    this.onEditNickname,
    this.onTap,
    this.showActions = true,
  });

  final FriendSchedule friend;
  final VoidCallback? onDelete;
  final String? displayName;
  final String? subtitle;
  final bool isFavorite;
  final VoidCallback? onToggleFavorite;
  final VoidCallback? onEditNickname;
  final VoidCallback? onTap;
  final bool showActions;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    final nameToShow = displayName?.trim().isNotEmpty == true
        ? displayName!
        : (friend.name.trim().isEmpty ? 'Friend' : friend.name);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AppCard(
        child: Row(
          children: [
            FriendAvatar(name: friend.name, photoUrl: friend.photoUrl),
            const Gap(12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: nameToShow),
                              if (isFavorite)
                                const WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Padding(
                                    padding: EdgeInsets.only(left: 4),
                                    child: AppIcon(
                                      Icons.star_rounded,
                                      color: AppPalette.favorite,
                                      size: 14,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (subtitle != null) ...[
                    const Gap(4),
                    Text(
                      subtitle!,
                      style: TextStyle(fontSize: 11, color: textSecondary),
                    ),
                  ],
                ],
              ),
            ),
            if (showActions && onToggleFavorite != null)
              IconButton(
                tooltip: isFavorite
                    ? 'Remove from favorites'
                    : 'Add to favorites',
                onPressed: onToggleFavorite,
                icon: AppIcon(
                  isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: isFavorite ? AppPalette.favorite : null,
                ),
              ),
            if (showActions && onEditNickname != null)
              IconButton(
                tooltip: 'Edit nickname',
                onPressed: onEditNickname,
                icon: const AppIcon(Icons.edit_outlined),
              ),
            if (showActions && onDelete != null)
              IconButton(
                tooltip: 'Remove schedule',
                onPressed: onDelete,
                icon: const AppIcon(Icons.delete_outline_rounded),
              ),
          ],
        ),
      ),
    );
  }
}

class FriendAvatar extends StatelessWidget {
  const FriendAvatar({
    super.key,
    required this.name,
    required this.photoUrl,
    this.size = 44,
    this.radius = 14,
  });

  final String name;
  final String? photoUrl;
  final double size;
  final double radius;

  String? _resolvePhotoUrl(String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) return null;
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return value;
    }
    if (value.startsWith('data:image/')) return value;
    final encoded = base64Url.encode(utf8.encode(value)).replaceAll('=', '');
    return '${ApiConfig.connectCdnBase}/img/thumb/$encoded.jpg';
  }

  Widget _initials(BuildContext context) {
    final letter = name.trim().characters.firstOrNull?.toUpperCase() ?? '?';
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: AppGlass.decorate(
        context,
        BoxDecoration(
          color: AppPalette.primary.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(radius),
        ),
        shadow: false,
      ),
      child: Text(
        letter,
        style: TextStyle(
          fontSize: size * 0.4,
          fontWeight: FontWeight.w700,
          color: AppPalette.primary,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final resolvedPhotoUrl = _resolvePhotoUrl(photoUrl);
    if (resolvedPhotoUrl == null) return _initials(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: CachedImage(
        url: resolvedPhotoUrl,
        fit: BoxFit.cover,
        width: size,
        height: size,
        placeholder: _initials(context),
        error: _initials(context),
      ),
    );
  }
}
