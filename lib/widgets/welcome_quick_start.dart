import 'package:flutter/material.dart';
import '../services/project_recovery_service.dart';

class WelcomeQuickStart extends StatelessWidget {
  final bool hasAutosave;
  final DateTime? autosaveTime;
  final List<RecentProjectEntry> recentProjects;
  final VoidCallback onRecoverAutosave;
  final VoidCallback onDismissAutosave;
  final VoidCallback onNewYoutube16x9;
  final VoidCallback onNewReels9x16;
  final VoidCallback onImportMedia;
  final VoidCallback onBrowseProject;
  final void Function(String path) onOpenRecentProject;

  const WelcomeQuickStart({
    super.key,
    required this.hasAutosave,
    required this.autosaveTime,
    required this.recentProjects,
    required this.onRecoverAutosave,
    required this.onDismissAutosave,
    required this.onNewYoutube16x9,
    required this.onNewReels9x16,
    required this.onImportMedia,
    required this.onBrowseProject,
    required this.onOpenRecentProject,
  });

  String _formatAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  Widget _buildQuickCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: accent.withAlpha(110)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: accent.withAlpha(32),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(icon, size: 17, color: accent),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 9.5, color: Colors.white54),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasAutosave) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withAlpha(26),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: const Color(0xFFF59E0B).withAlpha(140),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.restore_rounded,
                        size: 18,
                        color: Color(0xFFFBBF24),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Auto-Saved Session Found',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFFDE68A),
                              ),
                            ),
                            if (autosaveTime != null)
                              Text(
                                'Saved ${_formatAgo(autosaveTime!)}',
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  color: Colors.white60,
                                ),
                              ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: onDismissAutosave,
                        child: const Text(
                          'Dismiss',
                          style: TextStyle(fontSize: 10, color: Colors.white54),
                        ),
                      ),
                      const SizedBox(width: 4),
                      ElevatedButton(
                        onPressed: onRecoverAutosave,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFF59E0B),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          minimumSize: const Size(0, 28),
                        ),
                        child: const Text(
                          'Recover',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              const Row(
                children: [
                  Icon(
                    Icons.movie_creation_rounded,
                    size: 18,
                    color: Color(0xFF06B6D4),
                  ),
                  SizedBox(width: 7),
                  Text(
                    'Quick Start — FFmpeg Studio Pro',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _buildQuickCard(
                    icon: Icons.ondemand_video_rounded,
                    title: 'New 16:9 YouTube',
                    subtitle: '1920 × 1080 Landscape',
                    accent: const Color(0xFF06B6D4),
                    onTap: onNewYoutube16x9,
                  ),
                  const SizedBox(width: 8),
                  _buildQuickCard(
                    icon: Icons.smartphone_rounded,
                    title: 'New 9:16 Reels',
                    subtitle: '1080 × 1920 Vertical',
                    accent: const Color(0xFFA855F7),
                    onTap: onNewReels9x16,
                  ),
                  const SizedBox(width: 8),
                  _buildQuickCard(
                    icon: Icons.add_to_photos_rounded,
                    title: 'Import Media',
                    subtitle: 'Video, Audio, Image',
                    accent: const Color(0xFF10B981),
                    onTap: onImportMedia,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Text(
                    'Recent Projects',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.white70,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: onBrowseProject,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      minimumSize: Size.zero,
                    ),
                    icon: const Icon(
                      Icons.folder_open_rounded,
                      size: 13,
                      color: Color(0xFF38BDF8),
                    ),
                    label: const Text(
                      'Open .ffproj',
                      style: TextStyle(
                        fontSize: 10,
                        color: Color(0xFF38BDF8),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (recentProjects.isEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A1020),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: const Text(
                    'No recent projects yet. Drag & drop media anywhere or click a Quick Start option above.',
                    style: TextStyle(fontSize: 10.5, color: Colors.white38),
                  ),
                )
              else
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A1020),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    children: [
                      for (final rp in recentProjects.take(5))
                        InkWell(
                          onTap: () => onOpenRecentProject(rp.path),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.history_rounded,
                                  size: 14,
                                  color: Color(0xFF06B6D4),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        rp.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                      Text(
                                        rp.path,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 9,
                                          color: Colors.white38,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _formatAgo(rp.lastOpened),
                                  style: const TextStyle(
                                    fontSize: 9,
                                    color: Colors.white54,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
