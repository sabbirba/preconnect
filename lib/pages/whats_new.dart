import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_log.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/time_utils.dart';
import 'package:preconnect/tools/version_compare.dart';

typedef ReleaseNotes = ({String version, String date, List<String> entries});

List<ReleaseNotes> parseReleaseNotes(String changelog) {
  final device = kIsWeb
      ? null
      : const {
          TargetPlatform.iOS: 'iPhone',
          TargetPlatform.android: 'Android',
          TargetPlatform.macOS: 'Mac',
        }[defaultTargetPlatform];
  final releases = <ReleaseNotes>[];
  for (final line in const LineSplitter().convert(changelog)) {
    final heading = RegExp(
      r'^## \[(\d[\d.]*)\]\D*(\d{4}-\d{2}-\d{2})?',
    ).firstMatch(line);
    if (heading != null) {
      releases.add((
        version: heading.group(1)!,
        date: heading.group(2) ?? '',
        entries: [],
      ));
    } else if (line.startsWith('- ') && releases.isNotEmpty) {
      final entry = line.substring(2).trim();
      final only = RegExp(r'^(iPhone|Android|Mac)\b').firstMatch(entry);
      if (only == null || only.group(1) == device) {
        releases.last.entries.add(entry);
      }
    }
  }
  return releases.where((release) => release.entries.isNotEmpty).toList();
}

List<ReleaseNotes> unseenReleaseNotes(
  List<ReleaseNotes> releases,
  String? seen,
) {
  if (seen == null) return releases.take(1).toList();
  final saved = jsonDecode(seen) as Map<String, dynamic>;
  final version = '${saved['version']}';
  final entries = {...(saved['entries'] as List)};
  return [
    for (final release in releases)
      if (isNewerVersion(release.version, version))
        release
      else if (release.version == version)
        (
          version: release.version,
          date: release.date,
          entries: [
            for (final entry in release.entries)
              if (!entries.contains(entry)) entry,
          ],
        ),
  ].where((release) => release.entries.isNotEmpty).toList();
}

Map<String, List<String>> groupReleaseEntries(Iterable<String> entries) {
  final areas = <String, List<String>>{};
  final others = <String>[];
  for (final entry in entries) {
    final match = RegExp(r'^([^:.]{2,24}): (\S)(.*)$').firstMatch(entry);
    if (match == null) {
      others.add(entry);
    } else {
      (areas[match.group(1)!] ??= []).add(
        '${match.group(2)!.toUpperCase()}${match.group(3)}',
      );
    }
  }
  return {...areas, if (others.isNotEmpty) 'More Improvements': others};
}

abstract final class WhatsNew {
  static const String _seenKey = 'whats_new_seen';
  static const int _popupEntries = 6;
  static bool signedInAtLaunch = false;

  static Future<List<ReleaseNotes>> _load() async =>
      parseReleaseNotes(await rootBundle.loadString('CHANGELOG.md'));

  static Future<bool> showAfterUpdate(BuildContext context) async {
    final returning = signedInAtLaunch;
    signedInAtLaunch = false;
    try {
      final releases = await _load();
      if (releases.isEmpty) return false;
      final seen = await AppStorage.instance.getString(_seenKey);
      final latest = jsonEncode({
        'version': releases.first.version,
        'entries': releases.first.entries,
      });
      if (seen == latest) return false;
      final unseen = seen == null && !returning
          ? const <ReleaseNotes>[]
          : unseenReleaseNotes(releases, seen);
      final worthShowing = unseen.any(
        (release) =>
            release.entries.any((entry) => !entry.startsWith('Many fixes')),
      );
      if (worthShowing) {
        if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) {
          return false;
        }
        await AppStorage.instance.setString(_seenKey, latest);
        if (!context.mounted) return false;
        await _show(context, releases, unseen: unseen);
        return true;
      }
      await AppStorage.instance.setString(_seenKey, latest);
    } catch (error) {
      unawaited(AppLog.write('WhatsNew Error: $error'));
    }
    return false;
  }

  static Future<void> show(BuildContext context) async {
    final releases = await _load();
    if (context.mounted) await _show(context, releases);
  }

  static Future<void> _show(
    BuildContext context,
    List<ReleaseNotes> releases, {
    List<ReleaseNotes>? unseen,
  }) => showAppBottomSheet<void>(
    context,
    title: 'What\'s New',
    initialChildSize: unseen == null ? 0.8 : 0.6,
    builder: (_, _, _) => _ReleaseList(releases: releases, unseen: unseen),
  );
}

class _ReleaseList extends StatefulWidget {
  const _ReleaseList({required this.releases, this.unseen});

  final List<ReleaseNotes> releases;
  final List<ReleaseNotes>? unseen;

  @override
  State<_ReleaseList> createState() => _ReleaseListState();
}

class _ReleaseListState extends State<_ReleaseList> {
  late bool _showAll = widget.unseen == null;

  @override
  Widget build(BuildContext context) {
    var left = _showAll ? null : WhatsNew._popupEntries;
    final children = <Widget>[];
    for (final release in _showAll ? widget.releases : widget.unseen!) {
      if (left == 0) break;
      final entries = release.entries.take(left ?? release.entries.length);
      if (left != null) left -= entries.length;
      final date = DateTime.tryParse(release.date);
      children.add(
        AppSheetHeading(
          [
            'Version ${release.version}',
            if (date != null) AppTime.formatLongDate(date),
          ].join(' • '),
          divider: children.isNotEmpty,
        ),
      );
      for (final MapEntry(key: area, value: lines) in groupReleaseEntries(
        entries,
      ).entries) {
        children
          ..add(AppTitleText(title: area))
          ..addAll([
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  line,
                  style: TextStyle(
                    color: AppPalette.textSecondary(context),
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ),
          ])
          ..add(const Gap(14));
      }
    }
    if (!_showAll) {
      children.add(
        buildCenteredOutlinedActionButton(
          label: 'Show More',
          onPressed: () => setState(() => _showAll = true),
        ),
      );
    }
    return SheetListView(children: children);
  }
}
