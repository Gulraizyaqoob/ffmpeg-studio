import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/tool_command_registry.dart';

class CommandPaletteDialog extends StatefulWidget {
  final List<ToolCommand> commands;

  const CommandPaletteDialog({super.key, required this.commands});

  @override
  State<CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<CommandPaletteDialog> {
  final TextEditingController _searchController = TextEditingController();
  int _selectedIndex = 0;

  List<ToolCommand> get _filtered =>
      ToolCommandRegistry.search(_searchController.text, source: widget.commands);

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _moveSelection(int offset) {
    final count = _filtered.length;
    if (count == 0) return;
    setState(() => _selectedIndex = (_selectedIndex + offset) % count);
  }

  void _activate() {
    final filtered = _filtered;
    if (filtered.isEmpty) return;
    Navigator.of(context)
        .pop(filtered[_selectedIndex.clamp(0, filtered.length - 1).toInt()]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = _filtered;
    if (_selectedIndex >= filtered.length) _selectedIndex = 0;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _moveSelection(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _moveSelection(-1),
        const SingleActivator(LogicalKeyboardKey.enter): _activate,
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          backgroundColor: const Color(0xFF111827),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.white.withAlpha(28)),
          ),
          child: SizedBox(
            width: 570,
            height: 470,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                  child: TextField(
                    controller: _searchController,
                    autofocus: true,
                    onChanged: (_) => setState(() => _selectedIndex = 0),
                    onSubmitted: (_) => _activate(),
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: const Color(0xFF0B1220),
                      prefixIcon: const Icon(Icons.search_rounded,
                          color: Color(0xFF22D3EE), size: 18),
                      hintText: 'Search tools and actions…',
                      hintStyle: const TextStyle(color: Colors.white38),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: filtered.isEmpty
                      ? const Center(
                          child: Text('No matching tools.',
                              style: TextStyle(color: Colors.white54)),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final command = filtered[index];
                            final selected = index == _selectedIndex;
                            return ListTile(
                              dense: true,
                              selected: selected,
                              selectedTileColor:
                                  theme.colorScheme.primary.withAlpha(30),
                              leading: Icon(command.icon,
                                  color: selected
                                      ? const Color(0xFF22D3EE)
                                      : Colors.white54,
                                  size: 18),
                              title: Text(command.title,
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 12)),
                              subtitle: Text(command.description,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: Colors.white54, fontSize: 10)),
                              trailing: command.shortcut == null
                                  ? null
                                  : Text(command.shortcut!,
                                      style: const TextStyle(
                                          color: Colors.white54,
                                          fontFamily: 'Consolas',
                                          fontSize: 10)),
                              onTap: () => Navigator.of(context).pop(command),
                              onFocusChange: (focused) {
                                if (focused) {
                                  setState(() => _selectedIndex = index);
                                }
                              },
                            );
                          },
                        ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('↑ ↓ Navigate    Enter Open    Esc Close',
                        style: TextStyle(color: Colors.white38, fontSize: 10)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
