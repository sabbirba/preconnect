---
name: changelog
description: Keep CHANGELOG.md and the store notes current. Use in the same change as every feature, fix, design, wording, or platform update that students can notice, and before every commit, push, or release.
---

# Changelog

`CHANGELOG.md` is the only source for the Google Play, App Store, TestFlight, and Firefox release notes, and for What's New in the app. Update it in the same commit as the change, never later.

## When to Update

- Add an entry for anything a student can notice: features, fixes, design, wording, speed, removed options, and new minimum versions, on any platform.
- Skip internal work such as refactors, tests, workflows, and agent files, and say in the final report that no entry was needed.
- Before a commit, push, or release, compare `git diff` and `git log` since the last release tag with the changelog, and add whatever is missing.

## Where to Write

- Use the section that matches `version` in `pubspec.yaml`. Stores never read `[Unreleased]`, so leave it empty.
- If that section does not exist, add `## [x.y.z] — YYYY-MM-DD` right below `[Unreleased]`. Never change the version yourself.
- Never edit sections of older versions.
- Put the most useful entries first. Google Play shows only the first 480 characters.

## How to Write

- Write for students in plain language. Leave out commit hashes, file names, class names, and package names.
- Use one line per entry: `- Area: what changed and how it helps.` Write the area in Title Case, because What's New uses it as a heading. Start with `iPhone`, `Android`, or `Mac` when only that device is affected, and What's New hides the line everywhere else.
- Reword published lines only when needed, because What's New shows a changed line as new.
- Use sentence case, short sentences, and a full stop.
- Update the existing entry when the same feature changes again before release. Do not add a second one.
- Remove or correct an entry when its feature is removed or changed.
- Cover small fixes with the closing `- Many fixes.` line.
- Describe only what is in the code. Do not promise future work or include private student data.

## Store Notes

Run after every changelog edit, and commit the generated file with it:

```bash
./tool/store_notes.sh
```

It writes `android/fastlane/metadata/android/en-US/changelogs/default.txt`. Never edit that file by hand. The script fails when the version has no section or the notes are too long for a store. The release workflow runs the same script.
