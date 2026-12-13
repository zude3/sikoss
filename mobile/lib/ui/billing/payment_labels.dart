import '../../domain/models/record.dart';

const paymentSimulation =
    'SIMULASI: tidak ada uang yang dipindahkan. Kirim bukti transfer setelah membayar.';

String codeStatusLabel(String status) =>
    const {
      'active': 'Aktif',
      'used': 'Terpakai',
      'expired': 'Kedaluwarsa',
      'cancelled': 'Dibatalkan',
    }[status] ??
    status;

String paymentInstructions(RecordData bill, String method) {
  if (method == 'ewallet') {
    return 'Untuk simulasi e-wallet, gunakan kode sebagai nomor referensi.';
  }
  final account = [
    bill.text('bank'),
    bill.text('account_number'),
  ].where((part) => part.isNotEmpty).join(' · ');
  return account.isEmpty
      ? 'Rekening tujuan belum tersedia. Gunakan kode sebagai berita transfer dalam simulasi.'
      : 'Rekening tujuan untuk simulasi $account. Gunakan kode sebagai berita transfer.';
}
