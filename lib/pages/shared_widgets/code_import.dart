import 'package:file_selector/file_selector.dart' show XTypeGroup, openFile;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart'
    if (dart.library.js_interop) 'package:preconnect/tools/scanner_stub.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/clipboard_stub.dart'
    if (dart.library.js_interop) 'package:preconnect/tools/clipboard_web.dart';
import 'package:preconnect/tools/token_storage.dart';

class CodeImportView extends StatefulWidget {
  const CodeImportView({
    super.key,
    required this.onCode,
    required this.fileLabel,
    this.withCamera = true,
  });

  final Future<String?> Function(String code) onCode;
  final String fileLabel;
  final bool withCamera;

  @override
  State<CodeImportView> createState() => _CodeImportViewState();
}

class _CodeImportViewState extends State<CodeImportView> {
  late final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.unrestricted,
    cameraResolution: const Size(1920, 1080),
    autoZoom: true,
  );
  bool? _cameraGranted;
  bool _isEnablingCamera = false;
  bool _isSubmitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.withCamera) _ensureCameraPermission();
  }

  @override
  void dispose() {
    if (widget.withCamera) _controller.dispose();
    super.dispose();
  }

  Future<void> _ensureCameraPermission({
    bool openSettingsOnDeny = false,
  }) async {
    if (_isEnablingCamera) return;
    setState(() => _isEnablingCamera = true);
    final bool granted;
    try {
      granted = await PlatformPermissions.requestScannerCameraPermission();
    } catch (_) {
      if (mounted) {
        setState(() {
          _cameraGranted = false;
          _isEnablingCamera = false;
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _cameraGranted = granted);
    if (!granted && openSettingsOnDeny) {
      await openAppSettings();
    }
    if (mounted) {
      setState(() => _isEnablingCamera = false);
    }
  }

  void _show(String? error) {
    if (mounted && error != _error) setState(() => _error = error);
  }

  Future<void> _submit(String code) async {
    if (_isSubmitting) return;
    _isSubmitting = true;
    final error = await widget.onCode(code);
    _isSubmitting = error == null;
    _show(error);
  }

  Future<void> _importFile() async {
    final picked = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          label: widget.fileLabel,
          extensions: const ['txt'],
          mimeTypes: const ['text/plain'],
          uniformTypeIdentifiers: const ['public.plain-text'],
        ),
      ],
    );
    if (picked == null) return;
    final String text;
    try {
      text = await picked.readAsString();
    } catch (_) {
      return _show('Could not read the file.');
    }
    await _submit(text);
  }

  Future<void> _pasteCode() async {
    String? text;
    if (kIsWeb) {
      try {
        text = await readClipboardText();
      } catch (_) {}
    }
    if (text == null || text.trim().isEmpty) {
      try {
        text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      } catch (_) {}
    }
    final value = text?.trim() ?? '';
    if (value.isEmpty) return _show('The clipboard is empty.');
    await _submit(value);
  }

  Future<void> _pickImage() async {
    final String? value;
    try {
      value = await pickQrFromSystemImage();
    } catch (_) {
      return _show('Could not read the image.');
    }
    if (value == null) return;
    if (value.isEmpty) return _show('No QR code found in the image.');
    await _submit(value);
  }

  Widget _cameraUnavailable() {
    return Container(
      color: Colors.black,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppIcon(Icons.error_outline, color: Colors.white, size: 34),
          const Gap(12),
          const Text(
            'Camera Unavailable',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 16),
          ),
          const Gap(12),
          AppActionButton(
            onPressed: () => _ensureCameraPermission(openSettingsOnDeny: true),
            label: 'Retry Camera',
            foregroundColor: Colors.white,
          ),
        ],
      ),
    );
  }

  Widget _camera() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: AspectRatio(
        aspectRatio: 1,
        child: _cameraGranted == true
            ? MobileScanner(
                controller: _controller,
                fit: BoxFit.cover,
                errorBuilder: (context, error) => _cameraUnavailable(),
                onDetect: (capture) {
                  final value = capture.barcodes.firstOrNull?.rawValue?.trim();
                  if (value != null && value.isNotEmpty) _submit(value);
                },
              )
            : Center(
                child: AppActionButton(
                  onPressed: () {
                    if (kIsWeb) {
                      setState(() => _cameraGranted = true);
                      return;
                    }
                    _ensureCameraPermission(openSettingsOnDeny: true);
                  },
                  label: 'Tap to enable the camera',
                ),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.withCamera && _cameraGranted == null) {
      return AppCard(
        child: SizedBox(
          width: double.infinity,
          child: AppActionButton(
            onPressed: () => _ensureCameraPermission(openSettingsOnDeny: true),
            label: 'Enable Camera',
            isLoading: _isEnablingCamera,
          ),
        ),
      );
    }

    final paste = AppActionButton(
      onPressed: _pasteCode,
      icon: Icons.paste_rounded,
      label: 'Paste Code',
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.withCamera) ...[
          _camera(),
          const Gap(16),
        ] else ...[
          paste,
          const Gap(12),
        ],
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: widget.withCamera
                  ? paste
                  : AppActionButton(
                      onPressed: _pickImage,
                      icon: Icons.photo_library_outlined,
                      label: 'Import QR',
                    ),
            ),
            Expanded(
              child: AppActionButton(
                onPressed: _importFile,
                icon: Icons.file_open_outlined,
                label: 'Import File',
              ),
            ),
          ],
        ),
        if (widget.withCamera) ...[
          const Gap(12),
          AppActionButton(
            onPressed: _pickImage,
            icon: Icons.photo_library_outlined,
            label: 'Import QR',
          ),
        ],
        if (_error case final error?) ...[
          const Gap(8),
          Text(
            error,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: AppPalette.danger),
          ),
        ],
      ],
    );
  }
}
