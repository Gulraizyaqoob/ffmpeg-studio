import 'package:flutter/material.dart';
import '../services/batch_guard_service.dart';
import 'color_picker_dialog.dart';

/// Settings dialog to configure Batch Render Guard thresholds
/// (Storage Guard GB threshold, Thermal Cooldown trigger hours & cooldown minutes).
class BatchGuardSettingsDialog extends StatefulWidget {
  final String activeOutputDirectory;
  final Set<String> protectedSourcePaths;

  const BatchGuardSettingsDialog({
    super.key,
    required this.activeOutputDirectory,
    required this.protectedSourcePaths,
  });

  static Future<void> show(
    BuildContext context, {
    required String activeOutputDirectory,
    required Set<String> protectedSourcePaths,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => BatchGuardSettingsDialog(
        activeOutputDirectory: activeOutputDirectory,
        protectedSourcePaths: protectedSourcePaths,
      ),
    );
  }

  @override
  State<BatchGuardSettingsDialog> createState() =>
      _BatchGuardSettingsDialogState();
}

class _BatchGuardSettingsDialogState extends State<BatchGuardSettingsDialog> {
  late bool _enabled;
  late double _minFreeGb;
  late double _maxRenderHours;
  late int _cooldownMins;

  double? _currentFreeGb;
  bool _runningCleanup = false;
  String? _cleanupSummary;

  @override
  void initState() {
    super.initState();
    final s = BatchGuardService.settings;
    _enabled = s.enabled;
    _minFreeGb = s.minFreeDiskGb;
    _maxRenderHours = s.maxContinuousRenderHours;
    _cooldownMins = s.cooldownMinutes;
    _refreshDriveSpace();
  }

  Future<void> _refreshDriveSpace() async {
    final gb = await BatchGuardService.getAvailableDriveSpaceGb(
      widget.activeOutputDirectory,
    );
    if (mounted) setState(() => _currentFreeGb = gb);
  }

  Future<void> _runManualSafeCleanup() async {
    if (_runningCleanup) return;
    setState(() {
      _runningCleanup = true;
      _cleanupSummary = 'Running safe 3-tier cleanup (raw footage protected)...';
    });
    final report = await BatchGuardService.runPriorityStorageCleanup(
      outputDirectory: widget.activeOutputDirectory,
      protectedSourcePaths: widget.protectedSourcePaths,
      targetFreeGb: _minFreeGb,
    );
    if (!mounted) return;
    setState(() {
      _runningCleanup = false;
      _currentFreeGb = report.freeGbAfter;
      _cleanupSummary =
          'Deleted ${report.filesDeleted} temp/cache file(s) • Freed ${report.mbFreed.toStringAsFixed(1)} MB • '
          'Drive now has ${report.freeGbAfter.toStringAsFixed(1)} GB free.';
    });
  }

  void _save() {
    BatchGuardService.saveSettings(BatchGuardSettings(
      enabled: _enabled,
      minFreeDiskGb: _minFreeGb,
      maxContinuousRenderHours: _maxRenderHours,
      cooldownMinutes: _cooldownMins,
    ));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final live = BatchGuardService.liveState.value;

    return AlertDialog(
      backgroundColor: th.bgPanel,
      title: const Row(
        children: [
          Icon(Icons.shield_rounded, size: 18, color: Color(0xFF22D3EE)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Batch Render Guard Settings',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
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
              StudioCompactToggle(
                label: 'Enable Batch Render Guard (Overnight / Bulk Safety)',
                value: _enabled,
                activeColor: const Color(0xFF06B6D4),
                onChanged: (v) => setState(() => _enabled = v),
              ),
              const SizedBox(height: 10),

              // STORAGE GUARD SECTION
              const Text(
                '1. Windows Storage Guard (Auto-Cleanup)',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF67E8F9),
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: th.bgSurface,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _currentFreeGb != null
                          ? 'Target Drive Available Space: ${_currentFreeGb!.toStringAsFixed(1)} GB'
                          : 'Checking target drive space...',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: (_currentFreeGb != null &&
                                _currentFreeGb! < _minFreeGb)
                            ? Colors.amberAccent
                            : const Color(0xFF34D399),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Strict priority cleanup when below limit:\n'
                      '1) Duplicate temp files  ->  2) Old preview renders  ->  3) Completed export intermediates.\n'
                      'Raw source footage is NEVER deleted.',
                      style: TextStyle(fontSize: 9.5, color: Colors.white60),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  const Text(
                    'Min Free Disk',
                    style: TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                  Expanded(
                    child: Slider(
                      value: _minFreeGb,
                      min: 10.0,
                      max: 250.0,
                      divisions: 48,
                      onChanged: _enabled
                          ? (v) => setState(() => _minFreeGb = v)
                          : null,
                    ),
                  ),
                  Text(
                    '${_minFreeGb.round()} GB',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF67E8F9),
                    ),
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _runningCleanup ? null : _runManualSafeCleanup,
                  icon: const Icon(Icons.cleaning_services_rounded, size: 13.5),
                  label: Text(
                    _runningCleanup ? 'Cleaning...' : 'Run Safe Cleanup Now',
                    style: const TextStyle(fontSize: 10.5),
                  ),
                ),
              ),
              if (_cleanupSummary != null) ...[
                const SizedBox(height: 4),
                Text(
                  _cleanupSummary!,
                  style: const TextStyle(fontSize: 10, color: Color(0xFF34D399)),
                ),
              ],
              const Divider(height: 18, color: Color(0xFF283148)),

              // THERMAL COOLDOWN SECTION
              const Text(
                '2. Thermal Cooldown Timer (Auto-Pause & Auto-Resume)',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFFBBF24),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const Text(
                    'Pause After',
                    style: TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                  Expanded(
                    child: Slider(
                      value: _maxRenderHours,
                      min: 0.5,
                      max: 8.0,
                      divisions: 15,
                      onChanged: _enabled
                          ? (v) => setState(() => _maxRenderHours = v)
                          : null,
                    ),
                  ),
                  Text(
                    '${_maxRenderHours.toStringAsFixed(1)} hr',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFFBBF24),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  const Text(
                    'Cooldown Time',
                    style: TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                  Expanded(
                    child: Slider(
                      value: _cooldownMins.toDouble(),
                      min: 5.0,
                      max: 90.0,
                      divisions: 17,
                      onChanged: _enabled
                          ? (v) => setState(() => _cooldownMins = v.round())
                          : null,
                    ),
                  ),
                  Text(
                    '$_cooldownMins min',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFFBBF24),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Continuous render tracked: ${(live.continuousRenderSec / 60.0).toStringAsFixed(1)} min',
                      style: const TextStyle(fontSize: 10, color: Colors.white60),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      BatchGuardService.resetContinuousRenderTimer();
                      setState(() {});
                    },
                    child: const Text(
                      'Reset Timer',
                      style: TextStyle(fontSize: 10.5),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          onPressed: _save,
          icon: const Icon(Icons.save_rounded, size: 15),
          label: const Text('Save Guard Settings'),
        ),
      ],
    );
  }
}

/// Live countdown banner automatically visible whenever Thermal Cooldown pauses a batch queue.
class BatchCooldownBanner extends StatelessWidget {
  const BatchCooldownBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<BatchGuardLiveState>(
      valueListenable: BatchGuardService.liveState,
      builder: (_, st, __) {
        if (!st.isCoolingDown) return const SizedBox.shrink();
        final frac = st.cooldownTotalSec > 0
            ? (1.0 - (st.cooldownRemainingSec / st.cooldownTotalSec))
                .clamp(0.0, 1.0)
                .toDouble()
            : 0.0;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xFF451A03).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFF59E0B)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.thermostat_rounded,
                    size: 16,
                    color: Color(0xFFFBBF24),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Thermal Cooldown Active — Auto-Resuming in ${st.formattedCountdown}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFFDE68A),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: BatchGuardService.skipActiveCooldown,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 24),
                    ),
                    child: const Text(
                      'Resume Now',
                      style: TextStyle(fontSize: 10.5, color: Color(0xFF67E8F9)),
                    ),
                  ),
                  TextButton(
                    onPressed: BatchGuardService.cancelGuardWait,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 24),
                    ),
                    child: const Text(
                      'Cancel Queue',
                      style: TextStyle(fontSize: 10.5, color: Colors.redAccent),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: frac,
                minHeight: 3,
                backgroundColor: Colors.white12,
                valueColor:
                    const AlwaysStoppedAnimation<Color>(Color(0xFFFBBF24)),
              ),
            ],
          ),
        );
      },
    );
  }
}
