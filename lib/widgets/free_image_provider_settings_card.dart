import 'package:flutter/material.dart';
import '../services/free_image_provider_service.dart';
import 'color_picker_dialog.dart';

/// Clean 100% Free Multi-Provider Image Engine settings card for Documentary Studio Step 4.
/// Supports Cloudflare Workers AI, Hugging Face Serverless Free, Pollinations Zero-Account,
/// and Local Stable Diffusion WebUI with Auto-Fallback, Test Connection, and a 3-step 0-Cost Guide.
class FreeImageProviderSettingsCard extends StatefulWidget {
  final bool isBusy;
  final void Function(String status)? onStatus;
  final VoidCallback? onChanged;

  const FreeImageProviderSettingsCard({
    super.key,
    required this.isBusy,
    this.onStatus,
    this.onChanged,
  });

  @override
  State<FreeImageProviderSettingsCard> createState() =>
      _FreeImageProviderSettingsCardState();
}

class _FreeImageProviderSettingsCardState
    extends State<FreeImageProviderSettingsCard> {
  late final TextEditingController _cfAccountCtrl;
  late final TextEditingController _cfTokenCtrl;
  late final TextEditingController _hfTokenCtrl;
  late final TextEditingController _localUrlCtrl;

  bool _obscureCfToken = true;
  bool _obscureHfToken = true;
  bool _testing = false;
  bool _testOk = false;
  String? _testFeedback;

  @override
  void initState() {
    super.initState();
    FreeImageProviderService.loadSettings();
    final s = FreeImageProviderService.settings;
    _cfAccountCtrl = TextEditingController(text: s.cloudflareAccountId);
    _cfTokenCtrl = TextEditingController(text: s.cloudflareApiToken);
    _hfTokenCtrl = TextEditingController(text: s.huggingFaceToken);
    _localUrlCtrl = TextEditingController(text: s.localSdEndpoint);
  }

  @override
  void didUpdateWidget(covariant FreeImageProviderSettingsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final s = FreeImageProviderService.settings;
    if (_cfAccountCtrl.text != s.cloudflareAccountId) {
      _cfAccountCtrl.text = s.cloudflareAccountId;
    }
    if (_cfTokenCtrl.text != s.cloudflareApiToken) {
      _cfTokenCtrl.text = s.cloudflareApiToken;
    }
    if (_hfTokenCtrl.text != s.huggingFaceToken) {
      _hfTokenCtrl.text = s.huggingFaceToken;
    }
    if (_localUrlCtrl.text != s.localSdEndpoint) {
      _localUrlCtrl.text = s.localSdEndpoint;
    }
  }

  @override
  void dispose() {
    _cfAccountCtrl.dispose();
    _cfTokenCtrl.dispose();
    _hfTokenCtrl.dispose();
    _localUrlCtrl.dispose();
    super.dispose();
  }

  void _updateSettings(FreeImageProviderSettings next) {
    FreeImageProviderService.saveSettings(next);
    setState(() {});
    widget.onChanged?.call();
  }

  Future<void> _testConnection() async {
    if (_testing || widget.isBusy) return;
    final cur = FreeImageProviderService.settings;
    setState(() {
      _testing = true;
      _testFeedback = 'Testing ${cur.selectedProvider.shortBadge}...';
      _testOk = false;
    });
    final res = await FreeImageProviderService.testProviderConnection(
      cur.selectedProvider,
    );
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testOk = res.ok;
      _testFeedback = res.message;
    });
    widget.onStatus?.call(res.message);
  }

  Future<void> _showFreeSetupGuideDialog() async {
    final th = StudioTheme.current;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: th.bgPanel,
        title: const Row(
          children: [
            Icon(Icons.volunteer_activism_rounded,
                size: 18, color: Color(0xFF34D399)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Free Setup Guide (0 Cost — No Credit Card)',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 470,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _guideBox(
                  title: '1. Cloudflare Workers AI (Recommended — ~200+ Free/Day, No Watermark)',
                  accent: const Color(0xFFF59E0B),
                  steps: const [
                    'Step 1: Sign up free at dash.cloudflare.com (no credit card required).',
                    'Step 2: Copy your "Account ID" from the right sidebar of Workers & Pages.',
                    'Step 3: Go to My Profile -> API Tokens -> Create Token -> use the "Workers AI" template, copy the token, and paste both here.',
                  ],
                ),
                const SizedBox(height: 8),
                _guideBox(
                  title: '2. Hugging Face Serverless Free (Free Backup — FLUX.1-schnell)',
                  accent: const Color(0xFF22D3EE),
                  steps: const [
                    'Step 1: Create a free account at huggingface.co (no credit card required).',
                    'Step 2: Open Settings -> Access Tokens -> Create new token (Read / Inference).',
                    'Step 3: Paste the "hf_..." token here so Auto-Fallback switches cleanly if Cloudflare reaches its daily free quota.',
                  ],
                ),
                const SizedBox(height: 8),
                _guideBox(
                  title: '3. Instant Zero-Account Default (Pollinations Free Classic)',
                  accent: const Color(0xFF34D399),
                  steps: const [
                    'No account or key needed! Auto-Fallback automatically uses Pollinations Free Classic (with 46s rate-limit queue & 5% bottom-right edge trim) if no keys are entered.',
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Got It'),
          ),
        ],
      ),
    );
  }

  Widget _guideBox({
    required String title,
    required Color accent,
    required List<String> steps,
  }) {
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: StudioTheme.current.bgSurface,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: accent.withValues(alpha: 0.40)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
          const SizedBox(height: 5),
          for (final s in steps)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                s,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: Colors.white70,
                  height: 1.3,
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final s = FreeImageProviderService.settings;
    final busy = widget.isBusy;
    final effective = s.effectivePrimaryProvider;

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: th.bgInput,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: const Color(0xFF10B981).withValues(alpha: 0.42),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 14,
                color: Color(0xFF34D399),
              ),
              const SizedBox(width: 5),
              const Expanded(
                child: Text(
                  '100% Free Image Engine',
                  style: TextStyle(
                    fontSize: 10.8,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  effective.shortBadge,
                  style: const TextStyle(
                    fontSize: 8.2,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF34D399),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<FreeImageProvider>(
            value: s.selectedProvider,
            isDense: true,
            isExpanded: true,
            dropdownColor: th.bgPanel,
            style: const TextStyle(fontSize: 10.5, color: Colors.white),
            decoration: const InputDecoration(
              labelText: 'Primary Free Provider',
              isDense: true,
            ),
            items: FreeImageProvider.values
                .map((pvd) => DropdownMenuItem(
                      value: pvd,
                      child: Text(pvd.label, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: busy
                ? null
                : (v) {
                    if (v != null) {
                      _updateSettings(s.copyWith(selectedProvider: v));
                      setState(() => _testFeedback = null);
                    }
                  },
          ),
          const SizedBox(height: 6),

          // Provider-specific fields
          if (s.selectedProvider == FreeImageProvider.cloudflareWorkersAi) ...[
            TextField(
              controller: _cfAccountCtrl,
              enabled: !busy,
              style: const TextStyle(fontSize: 10.5, color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Cloudflare Account ID',
                isDense: true,
              ),
              onChanged: (v) =>
                  _updateSettings(s.copyWith(cloudflareAccountId: v.trim())),
            ),
            const SizedBox(height: 5),
            TextField(
              controller: _cfTokenCtrl,
              obscureText: _obscureCfToken,
              enabled: !busy,
              style: const TextStyle(fontSize: 10.5, color: Colors.white),
              decoration: InputDecoration(
                labelText: 'Cloudflare Workers AI API Token',
                isDense: true,
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureCfToken
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                    size: 14,
                  ),
                  onPressed: () =>
                      setState(() => _obscureCfToken = !_obscureCfToken),
                ),
              ),
              onChanged: (v) =>
                  _updateSettings(s.copyWith(cloudflareApiToken: v.trim())),
            ),
            const SizedBox(height: 5),
            DropdownButtonFormField<String>(
              value: FreeImageProviderService.cloudflareModels
                      .contains(s.cloudflareModel)
                  ? s.cloudflareModel
                  : FreeImageProviderService.cloudflareModels.first,
              isDense: true,
              isExpanded: true,
              dropdownColor: th.bgPanel,
              style: const TextStyle(fontSize: 10.2, color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Cloudflare Free Model',
                isDense: true,
              ),
              items: FreeImageProviderService.cloudflareModels
                  .map((m) => DropdownMenuItem(
                        value: m,
                        child: Text(m, overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: busy
                  ? null
                  : (v) {
                      if (v != null) {
                        _updateSettings(s.copyWith(cloudflareModel: v));
                      }
                    },
            ),
          ] else if (s.selectedProvider == FreeImageProvider.huggingFaceFree) ...[
            TextField(
              controller: _hfTokenCtrl,
              obscureText: _obscureHfToken,
              enabled: !busy,
              style: const TextStyle(fontSize: 10.5, color: Colors.white),
              decoration: InputDecoration(
                labelText: 'Hugging Face Free Token (hf_...)',
                isDense: true,
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureHfToken
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                    size: 14,
                  ),
                  onPressed: () =>
                      setState(() => _obscureHfToken = !_obscureHfToken),
                ),
              ),
              onChanged: (v) =>
                  _updateSettings(s.copyWith(huggingFaceToken: v.trim())),
            ),
          ] else if (s.selectedProvider ==
              FreeImageProvider.localStableDiffusion) ...[
            TextField(
              controller: _localUrlCtrl,
              enabled: !busy,
              style: const TextStyle(fontSize: 10.5, color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Local Automatic1111 / Forge Endpoint',
                isDense: true,
              ),
              onChanged: (v) =>
                  _updateSettings(s.copyWith(localSdEndpoint: v.trim())),
            ),
          ] else ...[
            const Text(
              'Instant zero-account mode: generates via Pollinations Free Classic with a 46s rate-limit queue (no key required).',
              style: TextStyle(fontSize: 9.5, color: Colors.white60),
            ),
          ],

          const SizedBox(height: 6),
          StudioCompactToggle(
            label: 'Auto-Fallback (100% Free Chain: Cloudflare -> HF -> Pollinations)',
            value: s.autoFallbackEnabled,
            activeColor: const Color(0xFF10B981),
            enabled: !busy,
            onChanged: (v) =>
                _updateSettings(s.copyWith(autoFallbackEnabled: v)),
          ),
          const SizedBox(height: 4),
          StudioCompactToggle(
            label: 'Auto-Crop 5% Edge (Pollinations Watermark Only)',
            value: s.autoCropPollinationsWatermark,
            activeColor: const Color(0xFF06B6D4),
            enabled: !busy,
            onChanged: (v) => _updateSettings(
              s.copyWith(autoCropPollinationsWatermark: v),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: (busy || _testing) ? null : _testConnection,
                  style: OutlinedButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                    minimumSize: const Size(0, 30),
                  ),
                  icon: const Icon(Icons.wifi_tethering_rounded, size: 13),
                  label: Text(
                    _testing ? 'Testing...' : 'Test Connection',
                    style: const TextStyle(fontSize: 10),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              OutlinedButton.icon(
                onPressed: _showFreeSetupGuideDialog,
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                  minimumSize: const Size(0, 30),
                ),
                icon: const Icon(
                  Icons.help_outline_rounded,
                  size: 13,
                  color: Color(0xFF34D399),
                ),
                label: const Text(
                  'Free Setup Guide (0 Cost)',
                  style: TextStyle(fontSize: 10, color: Color(0xFF34D399)),
                ),
              ),
            ],
          ),
          if (_testFeedback != null) ...[
            const SizedBox(height: 5),
            Text(
              _testFeedback!,
              style: TextStyle(
                fontSize: 9.5,
                color: _testOk ? Colors.greenAccent : Colors.amberAccent,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
