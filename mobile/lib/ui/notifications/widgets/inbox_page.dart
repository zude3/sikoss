import 'package:flutter/material.dart';

import '../../../domain/models/record.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../view_models/inbox_view_model.dart';

class InboxPage extends StatefulWidget {
  const InboxPage({super.key, required this.model, required this.onOpen});
  final InboxViewModel model;
  final ValueChanged<RecordData> onOpen;
  @override
  State<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends State<InboxPage> {
  bool unread = false;
  bool markingAll = false;

  Future<void> markAll() async {
    setState(() => markingAll = true);
    try {
      await widget.model.readAll();
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Notifikasi belum dapat ditandai dibaca.');
      }
    } finally {
      if (mounted) setState(() => markingAll = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notifikasi')),
    body: AsyncBody(
      model: widget.model,
      retry: widget.model.load,
      builder: (rows) {
        final visible = rows.where((entry) => !unread || !entry.has('read_at'));
        return RefreshIndicator(
          onRefresh: () async {
            await widget.model.load();
          },
          child: ListView(
            padding: const EdgeInsets.all(20),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const Heading(
                'Kabar terbaru',
                subtitle: 'Pembaruan kamar, booking, dan sewa.',
              ),
              Wrap(
                spacing: 7,
                children: [
                  ChoiceChip(
                    label: const Text('Semua'),
                    selected: !unread,
                    onSelected: (_) => setState(() => unread = false),
                  ),
                  ChoiceChip(
                    label: const Text('Belum dibaca'),
                    selected: unread,
                    onSelected: (_) => setState(() => unread = true),
                  ),
                  if (rows.any((entry) => !entry.has('read_at')))
                    TextButton(
                      onPressed: markingAll ? null : markAll,
                      child: const Text('Tandai semua dibaca'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (visible.isEmpty)
                const EmptyMessage(
                  'Belum ada notifikasi',
                  'Kabar tentang sewa akan muncul di sini.',
                  icon: Icons.notifications_none,
                ),
              for (final entry in visible)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Panel(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      leading: Glyph(switch (entry.text('module')) {
                        'catalog' => '38340',
                        'booking' => '16c29',
                        'billing' => 'ecadc',
                        'complaints' => '3de73',
                        _ => 'a64a9',
                      }, color: primary),
                      title: Text(
                        entry.text('title'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${entry.text('message')}\n${timeLabel(entry.text('created_at'))}',
                      ),
                      trailing: entry.has('read_at')
                          ? const Icon(Icons.chevron_right)
                          : const StatusBadge('new', label: 'Baru'),
                      onTap: () async {
                        try {
                          await widget.model.read(entry.id);
                        } catch (_) {
                          if (context.mounted) {
                            showMessage(
                              context,
                              'Notifikasi belum dapat ditandai dibaca.',
                            );
                          }
                        }
                        if (context.mounted) widget.onOpen(entry);
                      },
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}
