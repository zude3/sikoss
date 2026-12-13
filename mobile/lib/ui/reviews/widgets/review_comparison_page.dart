import 'package:flutter/material.dart';

import '../../../data/repositories/review_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../view_models/review_view_models.dart';
import 'review_pages.dart';

String _decimal(num value, int digits) =>
    value.toStringAsFixed(digits).replaceAll('.', ',');

class ReviewComparisonPage extends StatefulWidget {
  const ReviewComparisonPage({
    super.key,
    required this.repository,
    required this.properties,
  });

  final ReviewRepository repository;
  final List<RecordData> properties;

  @override
  State<ReviewComparisonPage> createState() => _ReviewComparisonPageState();
}

class _ReviewComparisonPageState extends State<ReviewComparisonPage> {
  late final vm = ReviewComparisonViewModel(widget.repository);
  late int? first = widget.properties.firstOrNull?.id;
  late int? second = widget.properties.length > 1
      ? widget.properties[1].id
      : null;

  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  Widget selection({required bool isFirst}) {
    final selected = isFirst ? first : second;
    final other = isFirst ? second : first;
    return DropdownButtonFormField<int>(
      key: ValueKey('${isFirst ? 'first' : 'second'}-$first-$second'),
      initialValue: selected,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: isFirst ? 'Kos pertama' : 'Kos kedua',
      ),
      items: [
        for (final property in widget.properties)
          if (property.id != other)
            DropdownMenuItem(
              value: property.id,
              child: Text(
                property.text('name'),
                overflow: TextOverflow.ellipsis,
              ),
            ),
      ],
      onChanged: vm.busy
          ? null
          : (value) {
              setState(() {
                if (isFirst) {
                  first = value;
                } else {
                  second = value;
                }
                vm.clear();
              });
            },
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vm,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Perbandingan kualitas kos')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Heading(
            'Bandingkan dua kos',
            subtitle: 'Nilai pengalaman penyewa dari seluruh ulasan. Ulasan positif adalah ulasan berbintang 4–5.',
          ),
          if (widget.properties.length < 2)
            const EmptyMessage(
              'Belum cukup kos',
              'Minimal dua kos harus tersedia untuk melakukan perbandingan.',
              icon: Icons.compare_arrows,
            )
          else ...[
            selection(isFirst: true),
            const SizedBox(height: 16),
            selection(isFirst: false),
            const SizedBox(height: 16),
            SikosButton(
              vm.error == null ? 'Bandingkan sekarang' : 'Coba lagi',
              busy: vm.busy,
              onPressed: first == null || second == null || first == second
                  ? null
                  : () => vm.compare(first!, second!),
            ),
            if (vm.error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(error, style: const TextStyle(color: red)),
              ),
            if (!vm.busy && vm.error == null && vm.value != null) ...[
              const SizedBox(height: 20),
              _ComparisonResult(data: vm.value!, repository: widget.repository),
            ],
          ],
        ],
      ),
    ),
  );
}

class _ComparisonResult extends StatelessWidget {
  const _ComparisonResult({required this.data, required this.repository});

  final RecordData data;
  final ReviewRepository repository;

  @override
  Widget build(BuildContext context) {
    final properties = data.records('properties');
    final comparable = data.flag('comparable');
    final higher = properties
        .where(
          (property) => property.id == data.number('higher_rated_property_id'),
        )
        .firstOrNull;

    TableRow row(String label, String Function(RecordData) value) => TableRow(
      children: [
        for (final text in [label, ...properties.map(value)])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Text(text, textAlign: TextAlign.center),
          ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                !comparable
                    ? 'Belum bisa dibandingkan'
                    : higher == null
                    ? 'Rata-rata rating kedua kos sama'
                    : '${higher.text('name')} memiliki rata-rata rating lebih tinggi',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 8),
              if (comparable) ...[
                Text(
                  'Selisih rating: ${_decimal(data.decimal('rating_difference')!, 2)} dari 5.',
                ),
                Text(
                  'Selisih ulasan positif: ${_decimal(data.decimal('positive_percentage_difference')!, 1)} poin persentase.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'Pertimbangkan juga jumlah ulasan pada masing-masing kos.',
                  style: TextStyle(color: muted),
                ),
              ] else
                const Text(
                  'Kedua kos perlu memiliki minimal satu ulasan untuk membandingkan rating.',
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              row('Indikator', (property) => property.text('name')),
              row(
                'Rata-rata rating',
                (property) => property.has('rating')
                    ? '${_decimal(property.decimal('rating')!, 2)} / 5'
                    : 'Belum ada rating',
              ),
              row('Jumlah ulasan', (property) => '${property.number('total')}'),
              row(
                'Ulasan positif',
                (property) => property.has('positive_percentage')
                    ? '${_decimal(property.decimal('positive_percentage')!, 1)}%'
                    : 'Belum ada ulasan',
              ),
              row(
                'Jumlah bintang 4–5',
                (property) => '${property.number('positive_count')}',
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        for (final property in properties)
          TextButton.icon(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => PropertyReviewsPage(
                  repository: repository,
                  property: property,
                ),
              ),
            ),
            icon: const Icon(Icons.rate_review_outlined),
            label: Text('Baca ulasan ${property.text('name')}'),
          ),
      ],
    );
  }
}
