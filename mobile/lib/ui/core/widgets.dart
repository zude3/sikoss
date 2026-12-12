import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';

import 'async_view_model.dart';
import 'theme.dart';

String rupiah(int value) =>
    'Rp${NumberFormat.decimalPattern('id_ID').format(value)}';

String dateLabel(String value) {
  final date = DateTime.tryParse(value.replaceFirst(' ', 'T'));
  return date == null ? value : DateFormat('d MMM yyyy', 'id_ID').format(date);
}

String timeLabel(String value) {
  final date = DateTime.tryParse('${value.replaceFirst(' ', 'T')}Z');
  return date == null
      ? dateLabel(value)
      : DateFormat('d MMM yyyy · HH.mm', 'id_ID').format(date.toLocal());
}

String isoDay(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

String billingPeriod(String value) {
  final date = DateTime.tryParse(value);
  return date == null ? value : DateFormat('MMMM yyyy', 'id_ID').format(date);
}

String statusLabel(String value) =>
    const {
      'pending': 'Menunggu',
      'approved': 'Disetujui',
      'rejected': 'Ditolak',
      'cancelled': 'Dibatalkan',
      'unpaid': 'Belum bayar',
      'overdue': 'Terlambat',
      'verifying': 'Menunggu verifikasi',
      'paid': 'Lunas',
      'received': 'Diterima',
      'processing': 'Diproses',
      'ready': 'Siap dikonfirmasi',
      'done': 'Selesai',
    }[value] ??
    value;

class Glyph extends StatelessWidget {
  const Glyph(this.asset, {super.key, this.size = 20, this.color});
  final String asset;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/figma/$asset.svg',
    width: size,
    height: size,
    colorFilter: color == null
        ? null
        : ColorFilter.mode(color!, BlendMode.srcIn),
  );
}

class Heading extends StatelessWidget {
  const Heading(this.title, {super.key, this.subtitle, this.eyebrow});
  final String title;
  final String? subtitle;
  final String? eyebrow;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (eyebrow != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Text(
              eyebrow!,
              style: const TextStyle(
                color: primary,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        Text(
          title,
          style: const TextStyle(
            fontSize: 26,
            height: 1.16,
            fontWeight: FontWeight.w800,
            color: ink,
          ),
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              subtitle!,
              style: const TextStyle(color: muted, fontSize: 14, height: 1.35),
            ),
          ),
      ],
    ),
  );
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.color = Colors.white,
  });
  final Widget child;
  final EdgeInsets padding;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: color == Colors.white ? border : color),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key, this.label});
  final String status;
  final String? label;
  @override
  Widget build(BuildContext context) {
    final (fill, foreground) = switch (status) {
      'approved' ||
      'paid' ||
      'done' ||
      'available' => (const Color(0xFFE6F0E5), green),
      'rejected' || 'overdue' || 'cancelled' => (const Color(0xFFF9E7E3), red),
      'pending' || 'unpaid' || 'full' => (const Color(0xFFFFEFD6), amber),
      _ => (tint, primary),
    };
    return Container(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(30),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      child: Text(
        label ?? statusLabel(status),
        style: TextStyle(
          color: foreground,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class SikosButton extends StatelessWidget {
  const SikosButton(
    this.text, {
    super.key,
    required this.onPressed,
    this.busy = false,
  });
  final String text;
  final VoidCallback? onPressed;
  final bool busy;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: onPressed == null ? null : gradient,
      borderRadius: BorderRadius.circular(13),
    ),
    child: SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
        onPressed: busy ? null : onPressed,
        child: busy
            ? const SizedBox(
                width: 19,
                height: 19,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    ),
  );
}

class DetailsRow extends StatelessWidget {
  const DetailsRow(this.label, this.value, {super.key});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: muted, fontSize: 13),
          ),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(
              color: ink,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
      ],
    ),
  );
}

class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({
    super.key,
    required this.model,
    required this.retry,
    required this.builder,
  });
  final AsyncViewModel<T> model;
  final VoidCallback retry;
  final Widget Function(T value) builder;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      if (model.value case final value?) return builder(value);
      if (model.error case final error?) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(error, textAlign: TextAlign.center),
                TextButton(onPressed: retry, child: const Text('Coba lagi')),
              ],
            ),
          ),
        );
      }
      return const Center(child: CircularProgressIndicator());
    },
  );
}

class EmptyMessage extends StatelessWidget {
  const EmptyMessage(
    this.title,
    this.body, {
    super.key,
    this.icon = Icons.inbox_outlined,
  });
  final String title;
  final String body;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      children: [
        Icon(icon, color: primary, size: 32),
        const SizedBox(height: 8),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        Text(
          body,
          textAlign: TextAlign.center,
          style: const TextStyle(color: muted),
        ),
      ],
    ),
  );
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> confirmAction(
  BuildContext context,
  String title,
  String description,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
