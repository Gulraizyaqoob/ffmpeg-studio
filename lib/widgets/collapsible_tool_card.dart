import 'dart:io';

import 'package:flutter/material.dart';

import '../services/tool_command_registry.dart';
import '../services/tool_preferences_service.dart';

class CollapsibleToolCard extends StatefulWidget {
  final String commandId;
  final String title;
  final Widget child;
  final String? badge;
  final IconData? icon;
  final String category;
  final Color accent;
  final bool initiallyExpanded;

  const CollapsibleToolCard({
    super.key,
    required this.commandId,
    required this.title,
    required this.child,
    this.badge,
    this.icon,
    this.category = 'Tools',
    this.accent = const Color(0xFF06B6D4),
    this.initiallyExpanded = false,
  });

  @override
  State<CollapsibleToolCard> createState() => _CollapsibleToolCardState();
}

class _CollapsibleToolCardState extends State<CollapsibleToolCard> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  void initState() {
    super.initState();
    ToolPreferencesService.ensureLoaded();
    ToolCommandRegistry.requestedFocusId.addListener(_onRequestedFocus);
    _onRequestedFocus();
  }

  @override
  void didUpdateWidget(covariant CollapsibleToolCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.commandId != widget.commandId) _onRequestedFocus();
  }

  @override
  void dispose() {
    ToolCommandRegistry.requestedFocusId.removeListener(_onRequestedFocus);
    super.dispose();
  }

  void _onRequestedFocus() {
    if (ToolCommandRegistry.requestedFocusId.value != widget.commandId) return;
    if (mounted) {
      setState(() => _expanded = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 180),
          alignment: 0.12,
        );
      });
    } else {
      _expanded = true;
    }
    ToolCommandRegistry.clearFocus(widget.commandId);
  }

  Future<void> _togglePin(Set<String> pinned) async {
    final currentlyPinned = pinned.contains(widget.commandId);
    if (!currentlyPinned && pinned.length >= 5) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Pin up to five tools for quick access.')),
      );
      return;
    }
    try {
      await ToolPreferencesService.setPinned(
          widget.commandId, !currentlyPinned);
    } on FileSystemException catch (error) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Could not save pinned tools: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: ToolPreferencesService.pinnedToolIds,
      builder: (context, pinned, _) {
        final isPinned = pinned.contains(widget.commandId);
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: widget.accent.withAlpha(72)),
          ),
          child: Column(
            children: [
              InkWell(
                onTap: () => setState(() => _expanded = !_expanded),
                borderRadius: BorderRadius.circular(9),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                  child: Row(
                    children: [
                      Icon(
                        _expanded
                            ? Icons.expand_more_rounded
                            : Icons.chevron_right_rounded,
                        color: widget.accent,
                        size: 18,
                      ),
                      if (widget.icon != null) ...[
                        const SizedBox(width: 4),
                        Icon(widget.icon, color: widget.accent, size: 14),
                      ],
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: widget.accent,
                                fontSize: 11,
                                fontWeight: FontWeight.bold)),
                      ),
                      if (widget.badge != null)
                        Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: Text(widget.badge!,
                              style: const TextStyle(
                                  color: Colors.white38, fontSize: 9)),
                        ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 26, minHeight: 26),
                        tooltip: isPinned ? 'Unpin tool' : 'Pin to Favorites',
                        icon: Icon(
                          isPinned ? Icons.star_rounded : Icons.star_border_rounded,
                          size: 16,
                          color: isPinned
                              ? const Color(0xFFFBBF24)
                              : Colors.white38,
                        ),
                        onPressed: () => _togglePin(pinned),
                      ),
                    ],
                  ),
                ),
              ),
              if (_expanded)
                Padding(
                  padding: const EdgeInsets.fromLTRB(9, 0, 9, 9),
                  child: widget.child,
                ),
            ],
          ),
        );
      },
    );
  }
}

class PinnedFavoritesSection extends StatelessWidget {
  final int tabIndex;

  const PinnedFavoritesSection({super.key, required this.tabIndex});

  @override
  Widget build(BuildContext context) {
    ToolPreferencesService.ensureLoaded();
    final available = ToolCommandRegistry.commands
        .where((command) => command.tabIndex == tabIndex)
        .toList();
    return ValueListenableBuilder<Set<String>>(
      valueListenable: ToolPreferencesService.pinnedToolIds,
      builder: (context, pinned, _) {
        final favorites =
            available.where((command) => pinned.contains(command.id)).toList();
        if (favorites.isEmpty) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: const Color(0xFF111827),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFFBBF24).withAlpha(80)),
          ),
          child: Wrap(
            spacing: 5,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Pinned Favorites',
                  style: TextStyle(
                      color: Color(0xFFFBBF24),
                      fontSize: 10,
                      fontWeight: FontWeight.bold)),
              for (final command in favorites)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(command.icon, size: 13),
                  label: Text(command.title,
                      style: const TextStyle(fontSize: 9)),
                  onPressed: () =>
                      ToolCommandRegistry.requestFocus(command.id),
                ),
            ],
          ),
        );
      },
    );
  }
}
